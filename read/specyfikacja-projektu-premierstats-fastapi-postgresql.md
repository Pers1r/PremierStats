# Specyfikacja Projektu: PremierStats

**Wersja:** 2.0 (Docelowa specyfikacja produkcyjna)\
**Autor:** Markiian Novytskyi\
**Przedmiot:** Bazy danych 1 (BD1 2026/27), AGH WFiIS\
**Stos technologiczny:**

* **Baza danych:** PostgreSQL 15+ (serwer studencki Pascal / lokalny Docker)
* **Backend & Frontend (SSR / Web API):** Python 3.11+ · **FastAPI** · `Jinja2Templates` · `psycopg2`
* **Źródło danych (ETL / Seed):** biblioteka Python **`premier-league==1.0.4`**

---

## 1. Cel systemu i architektura

**PremierStats** to aplikacja webowa z relacyjną bazą danych PostgreSQL, umożliwiająca kibicom przeglądanie aktualnej tabeli Premier League, terminarza kolejek, profili drużyn i statystyk zawodników, a administratorom zarządzanie meczami, wynikami, kadrami i zdarzeniami meczowymi.

### Schemat przepływu danych

```text
[premier-league 1.0.4] ──(skrypt ETL: etl_sync.py)──► [PostgreSQL (3NF + triggery + widoki)]
                                                              ▲
                                                              │ (psycopg2, parametryzowane SQL)
                                                              ▼
                              [Przeglądarka] ◄──HTML/JSON── [FastAPI + Jinja2]
```

---

## 2. Wymagania funkcjonalne (Backlog MoSCoW)

### Rola: Kibic

| ID | Priorytet | User Story | Pokrycie w bazie danych |
| :--- | :---: | :--- | :--- |
| **F-01** | **\[M\]** | Aktualna tabela Premier League z pozycją drużyny | Widok `v_tabela_ligowa` (M, W, R, P, GZ, GS, +/-, Pkt, czyste konta) |
| **F-02** | **\[M\]** | Lista meczów w wybranej kolejce | Kolumna `mecz.kolejka` + indeks `idx_mecz_sezon_kolejka` |
| **F-03** | **\[M\]** | Profil wybranej drużyny (kadra, stadion, wyniki) | `zespol` + `stadion` + `zawodnik` + `pozycja` |
| **F-04** | **\[M\]** | Filtrowanie graczy wg zdobytych goli (ranking strzelców) | Widok `v_kibic_najlepsi_strzelcy` (`SUM(gole)`, `SUM(asysty)`) |
| **F-05** | **\[S\]** | Wyszukiwanie zawodnika po nazwisku | Indeks `idx_zawodnik_nazwisko` (`ILIKE`) |
| **F-06** | **\[S\]** | Pełny terminarz wybranej drużyny | Zapytanie po `id_gospodarza` / `id_goscia` |
| **F-07** | **\[S\]** | Sortowanie drużyn wg czystych kont | Kolumna `czyste_konta` w `v_tabela_ligowa` |
| **F-08** | **\[C\]** | Szczegóły zakończonego meczu (strzelcy, asysty, kartki) | Tabela `zdarzenie_meczowe` (`gol`, `samobojczy`, `zolta_kartka`, `czerwona_kartka`) |
| **F-09** | **\[C\]** | Porównanie statystyk dwóch zawodników | Zapytanie agregujące po `wystep` dla dwóch `id_zawodnika` |
| **F-10** | **\[W\]** | Historia bezpośrednich spotkań (H2H) | `mecz` po parze zespołów we wszystkich sezonach |
| **F-11** | **\[W\]** | Zmiana przeglądane go sezonu | Relacja `sezon (1) : (N) mecz` + filtr `id_sezonu` |

### Rola: Administrator

| ID | Priorytet | User Story | Pokrycie w bazie / API |
| :--- | :---: | :--- | :--- |
| **A-01** | **\[M\]** | Ręczne dodanie nowego meczu do terminarza | `POST /admin/mecze` + walidacja `id_gospodarza <> id_goscia` |
| **A-02** | **\[M\]** | Wprowadzenie wyniku zakończonego meczu | `PATCH /admin/mecze/{id}/wynik` + funkcja `wprowadz_wynik_meczu` + trigger |
| **A-03** | **\[S\]** | Transfer zawodnika do innej drużyny | `PATCH /admin/zawodnicy/{id}/transfer` |
| **A-04** | **\[S\]** | Dodanie nowej drużyny (beniaminka) | `POST /admin/zespoly` |
| **A-05** | **\[C\]** | Przypisanie strzelców, asystentów i kartek do meczu | `POST /admin/mecze/{id}/zdarzenia` (`zdarzenie_meczowe`) |
| **A-06** | **\[C\]** | Edycja profilu zawodnika (np. pozycji) | `PUT /admin/zawodnicy/{id}` |

---

## 3. Doszlifowany schemat bazy danych (PostgreSQL 15+, 3NF)

Zmiany względem wersji z Lab06:

1. Usunięto podwójne cudzysłowy z nazw (spójne `snake_case`, brak problemów z *case-sensitivity*).
2. Dodano **`kolejka`**, **`status`** (`zaplanowany`, `w_trakcie`, `zakonczony`, `przelozony`) oraz ograniczenia integralności (`id_gospodarza <> id_goscia`, nieujemne bramki) w tabeli `mecz`.
3. Dodano **`external_id`** (np. z API `premier-league 1.0.4`) w tabelach `zespol`, `zawodnik`, `mecz`, aby import ETL był **idempotentny** (`ON CONFLICT DO UPDATE`).
4. Dodano tabelę **`zdarzenie_meczowe`** dla szczegółów meczu (strzelcy, asystenci, kartki, minuta) — wymaganie **F-08** i **A-05**.
5. Dodano **`ON DELETE CASCADE`** dla `wystep` i `zdarzenie_meczowe`.
6. Zastąpiono puste `v_tabela_ligowa` pełnym widokiem liczącym punkty, bramki i czyste konta bezpośrednio z bazy.

```sql
-- =============================================================================
-- PremierStats: Kompletny schemat DDL (PostgreSQL 15+)
-- =============================================================================

CREATE TABLE sezon (
    id_sezonu       SERIAL PRIMARY KEY,
    nazwa           VARCHAR(20) NOT NULL UNIQUE,   -- np. '2025/26'
    rok_start       SMALLINT    NOT NULL CHECK (rok_start BETWEEN 1992 AND 2100),
    czy_aktywny     BOOLEAN     NOT NULL DEFAULT FALSE
);

CREATE TABLE stadion (
    id_stadionu     SERIAL PRIMARY KEY,
    nazwa           VARCHAR(100) NOT NULL UNIQUE,
    miasto          VARCHAR(80),
    pojemnosc       INTEGER CHECK (pojemnosc IS NULL OR pojemnosc > 0)
);

CREATE TABLE pozycja (
    id_pozycji      SERIAL PRIMARY KEY,
    kod             VARCHAR(5)  NOT NULL UNIQUE,   -- GK, DEF, MID, FWD
    nazwa           VARCHAR(50) NOT NULL UNIQUE    -- Bramkarz, Obrońca, Pomocnik, Napastnik
);

CREATE TABLE zespol (
    id_zespolu      SERIAL PRIMARY KEY,
    external_id     VARCHAR(64) UNIQUE,            -- ID z biblioteki premier-league 1.0.4
    nazwa           VARCHAR(100) NOT NULL UNIQUE,
    skrot           VARCHAR(5) UNIQUE,             -- MCI, ARS, LIV
    id_stadionu     INTEGER REFERENCES stadion(id_stadionu) ON DELETE SET NULL,
    logo_url        TEXT
);

CREATE TABLE zawodnik (
    id_zawodnika    SERIAL PRIMARY KEY,
    external_id     VARCHAR(64) UNIQUE,            -- ID z biblioteki premier-league 1.0.4
    id_zespolu      INTEGER NOT NULL REFERENCES zespol(id_zespolu) ON DELETE RESTRICT,
    id_pozycji      INTEGER NOT NULL REFERENCES pozycja(id_pozycji) ON DELETE RESTRICT,
    imie            VARCHAR(60) NOT NULL,
    nazwisko        VARCHAR(80) NOT NULL,
    numer_koszulki  SMALLINT CHECK (numer_koszulki IS NULL OR numer_koszulki BETWEEN 1 AND 99),
    narodowosc      VARCHAR(60),
    data_urodzenia  DATE
);

CREATE TABLE mecz (
    id_meczu         SERIAL PRIMARY KEY,
    external_id      VARCHAR(64) UNIQUE,           -- ID z biblioteki premier-league 1.0.4
    id_sezonu        INTEGER NOT NULL REFERENCES sezon(id_sezonu) ON DELETE CASCADE,
    kolejka          SMALLINT NOT NULL CHECK (kolejka BETWEEN 1 AND 38),
    id_gospodarza    INTEGER NOT NULL REFERENCES zespol(id_zespolu) ON DELETE RESTRICT,
    id_goscia        INTEGER NOT NULL REFERENCES zespol(id_zespolu) ON DELETE RESTRICT,
    data_meczu       TIMESTAMP,
    status           VARCHAR(20) NOT NULL DEFAULT 'zaplanowany'
                     CHECK (status IN ('zaplanowany', 'w_trakcie', 'zakonczony', 'przelozony')),
    gole_gospodarzy  SMALLINT CHECK (gole_gospodarzy IS NULL OR gole_gospodarzy >= 0),
    gole_gosci       SMALLINT CHECK (gole_gosci IS NULL OR gole_gosci >= 0),
    CHECK (id_gospodarza <> id_goscia),
    CHECK (
        status <> 'zakonczony'
        OR (gole_gospodarzy IS NOT NULL AND gole_gosci IS NOT NULL)
    )
);

CREATE TABLE wystep (
    id_zawodnika    INTEGER NOT NULL REFERENCES zawodnik(id_zawodnika) ON DELETE CASCADE,
    id_meczu        INTEGER NOT NULL REFERENCES mecz(id_meczu) ON DELETE CASCADE,
    minuty          SMALLINT NOT NULL DEFAULT 0 CHECK (minuty BETWEEN 0 AND 130),
    gole            SMALLINT NOT NULL DEFAULT 0 CHECK (gole >= 0),
    asysty          SMALLINT NOT NULL DEFAULT 0 CHECK (asysty >= 0),
    zolte_kartki    SMALLINT NOT NULL DEFAULT 0 CHECK (zolte_kartki BETWEEN 0 AND 2),
    czerwona_kartka BOOLEAN  NOT NULL DEFAULT FALSE,
    PRIMARY KEY (id_zawodnika, id_meczu)
);

CREATE TABLE zdarzenie_meczowe (
    id_zdarzenia    SERIAL PRIMARY KEY,
    id_meczu        INTEGER NOT NULL REFERENCES mecz(id_meczu) ON DELETE CASCADE,
    id_zawodnika    INTEGER NOT NULL REFERENCES zawodnik(id_zawodnika) ON DELETE CASCADE,
    id_asystenta    INTEGER REFERENCES zawodnik(id_zawodnika) ON DELETE SET NULL,
    minuta          SMALLINT NOT NULL CHECK (minuta BETWEEN 1 AND 130),
    typ             VARCHAR(20) NOT NULL
                    CHECK (typ IN ('gol', 'karny', 'samobojczy', 'zolta_kartka', 'czerwona_kartka'))
);

-- Indeksy wydajnościowe pod filtry FastAPI
CREATE INDEX idx_mecz_sezon_kolejka   ON mecz (id_sezonu, kolejka);
CREATE INDEX idx_mecz_zespoly         ON mecz (id_gospodarza, id_goscia);
CREATE INDEX idx_zawodnik_nazwisko    ON zawodnik (nazwisko);
CREATE INDEX idx_zawodnik_zespol      ON zawodnik (id_zespolu);
CREATE INDEX idx_zdarzenie_mecz       ON zdarzenie_meczowe (id_meczu, minuta);

-- Dane słownikowe
INSERT INTO pozycja (kod, nazwa) VALUES
('GK',  'Bramkarz'),
('DEF', 'Obrońca'),
('MID', 'Pomocnik'),
('FWD', 'Napastnik')
ON CONFLICT (kod) DO NOTHING;
```

### 3.1. Wyzwalacz i funkcja biznesowa (utrzymane z Lab07–08)

```sql
CREATE OR REPLACE FUNCTION waliduj_wynik_meczu()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF (NEW.gole_gospodarzy IS NOT NULL AND NEW.gole_gospodarzy < 0) OR
       (NEW.gole_gosci IS NOT NULL AND NEW.gole_gosci < 0) THEN
        RAISE EXCEPTION 'Liczba bramek nie może być ujemna (podano: % : %)',
            NEW.gole_gospodarzy, NEW.gole_gosci;
    END IF;
    IF NEW.id_gospodarza = NEW.id_goscia THEN
        RAISE EXCEPTION 'Zespół nie może grać sam ze sobą (id_zespolu = %)', NEW.id_gospodarza;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_waliduj_wynik_meczu
BEFORE INSERT OR UPDATE ON mecz
FOR EACH ROW EXECUTE FUNCTION waliduj_wynik_meczu();

CREATE OR REPLACE FUNCTION wprowadz_wynik_meczu(
    p_id_meczu integer,
    p_gole_gospodarzy integer,
    p_gole_gosci integer
)
RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    UPDATE mecz
    SET gole_gospodarzy = p_gole_gospodarzy,
        gole_gosci      = p_gole_gosci,
        status          = 'zakonczony'
    WHERE id_meczu = p_id_meczu;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mecz o ID % nie istnieje w bazie.', p_id_meczu;
    END IF;

    RETURN 'Zaktualizowano wynik meczu ID ' || p_id_meczu || ' na ' ||
           p_gole_gospodarzy || ':' || p_gole_gosci;
END;
$$;
```

### 3.2. Widoki raportowe dla FastAPI

```sql
-- 1. Aktualna tabela ligowa (dla aktywnego lub dowolnego sezonu) — F-01, F-07
CREATE OR REPLACE VIEW v_tabela_ligowa AS
WITH mecze_rozpisane AS (
    SELECT id_sezonu, id_gospodarza AS id_zespolu,
           gole_gospodarzy AS gz, gole_gosci AS gs
    FROM mecz WHERE status = 'zakonczony'
    UNION ALL
    SELECT id_sezonu, id_goscia AS id_zespolu,
           gole_gosci AS gz, gole_gospodarzy AS gs
    FROM mecz WHERE status = 'zakonczony'
)
SELECT
    mr.id_sezonu,
    z.id_zespolu,
    z.nazwa                                                           AS zespol,
    COUNT(*)                                                          AS mecze,
    COUNT(*) FILTER (WHERE mr.gz > mr.gs)                             AS wygrane,
    COUNT(*) FILTER (WHERE mr.gz = mr.gs)                             AS remisy,
    COUNT(*) FILTER (WHERE mr.gz < mr.gs)                             AS porazki,
    SUM(mr.gz)                                                        AS bramki_zdobyte,
    SUM(mr.gs)                                                        AS bramki_stracone,
    SUM(mr.gz) - SUM(mr.gs)                                           AS bilans,
    COUNT(*) FILTER (WHERE mr.gs = 0)                                 AS czyste_konta,
    SUM(CASE WHEN mr.gz > mr.gs THEN 3 WHEN mr.gz = mr.gs THEN 1 ELSE 0 END) AS punkty
FROM mecze_rozpisane mr
JOIN zespol z ON z.id_zespolu = mr.id_zespolu
GROUP BY mr.id_sezonu, z.id_zespolu, z.nazwa
ORDER BY punkty DESC, bilans DESC, bramki_zdobyte DESC, z.nazwa;

-- 2. Ranking strzelców — F-04
CREATE OR REPLACE VIEW v_kibic_najlepsi_strzelcy AS
SELECT
    z.id_zawodnika,
    z.imie,
    z.nazwisko,
    zes.nazwa       AS zespol,
    p.kod           AS pozycja,
    COUNT(w.id_meczu) AS mecze,
    COALESCE(SUM(w.gole), 0)   AS gole,
    COALESCE(SUM(w.asysty), 0) AS asysty
FROM zawodnik z
JOIN zespol zes  ON zes.id_zespolu = z.id_zespolu
JOIN pozycja p   ON p.id_pozycji   = z.id_pozycji
LEFT JOIN wystep w ON w.id_zawodnika = z.id_zawodnika
GROUP BY z.id_zawodnika, z.imie, z.nazwisko, zes.nazwa, p.kod
ORDER BY gole DESC, asysty DESC, z.nazwisko;

-- 3. Mecze do uzupełnienia dla administratora — A-02
CREATE OR REPLACE VIEW v_admin_mecze_do_uzupelnienia AS
SELECT
    m.id_meczu, m.kolejka, m.data_meczu,
    g.nazwa AS gospodarz, d.nazwa AS gosc
FROM mecz m
JOIN zespol g ON g.id_zespolu = m.id_gospodarza
JOIN zespol d ON d.id_zespolu = m.id_goscia
WHERE m.status <> 'zakonczony'
   OR m.gole_gospodarzy IS NULL
   OR m.gole_gosci IS NULL
ORDER BY m.kolejka, m.data_meczu;
```

---

## 4. Integracja danych z biblioteką `premier-league==1.0.4`

### 4.1. Instalacja

```bash
pip install premier-league==1.0.4 fastapi uvicorn jinja2 psycopg2-binary
```

### 4.2. Zasada działania skryptu ETL (`etl_sync.py`)

1. Skrypt pobiera dane o klubach, tabeli i meczach / strzelcach z pakietu `premier_league`.
2. Każdy rekord otrzymuje stabilny identyfikator `external_id` (lub nazwę z `UNIQUE`), dzięki czemu wielokrotne uruchamianie importu nie tworzy duplikatów (`INSERT ... ON CONFLICT DO UPDATE`).
3. Mapowanie pozycji tekstowych z biblioteki odbywa się przez słownik `pozycja` (`GK`/`DEF`/`MID`/`FWD`).
4. Połączenie z PostgreSQL korzysta wyłącznie ze zmiennych środowiskowych (`PGHOST`, `PGDATABASE`, `PGUSER`, `~/.pgpass`) — **zero haseł w kodzie**.

---

## 5. Architektura aplikacji FastAPI (Frontend + REST API)

### 5.1. Struktura katalogów

```text
premierstats/
├── app/
│   ├── main.py              # Punkty końcowe FastAPI (HTML + JSON)
│   ├── db.py                # Połączenie psycopg2 (PGHOST/PGDATABASE/PGUSER + ~/.pgpass)
│   ├── etl_sync.py          # Import danych z premier-league 1.0.4
│   └── templates/
│       ├── base.html        # Wspólny layout (nawigacja: Tabela, Kolejki, Strzelcy, Admin)
│       ├── tabela.html      # Widok tabeli ligowej (F-01, F-07)
│       ├── kolejka.html     # Widok meczów w kolejce (F-02)
│       ├── druzyna.html     # Profil drużyny i kadra (F-03, F-06)
│       ├── strzelcy.html    # Ranking strzelców i wyszukiwarka (F-04, F-05)
│       └── admin.html       # Panel administratora (A-01 – A-06)
├── sql/
│   └── schema.sql           # DDL, indeksy, triggery, funkcje, widoki
└── requirements.txt
```

### 5.2. Mapa endpointów FastAPI

| Metoda | Ścieżka | Opis | Powiązanie |
| :---: | :--- | :--- | :--- |
| `GET` | `/` | Tabela ligowa (parametr `?sezon_id=&sort=punkty\|czyste_konta`) | **F-01, F-07, F-11** |
| `GET` | `/kolejka/{nr}` | Lista meczów w wybranej kolejce | **F-02** |
| `GET` | `/druzyny/{id_zespolu}` | Profil drużyny, stadion, kadra, terminarz | **F-03, F-06** |
| `GET` | `/strzelcy` | Ranking strzelców (parametr `?min_gole=&q=nazwisko`) | **F-04, F-05** |
| `GET` | `/mecze/{id_meczu}` | Szczegóły meczu (strzelcy, asysty, kartki) | **F-08** |
| `GET` | `/porownanie?z1=&z2=` | Porównanie dwóch zawodników | **F-09** |
| `GET` | `/h2h?t1=&t2=` | Historia spotkań dwóch drużyn | **F-10** |
| `GET` | `/admin` | Formularze: dodanie meczu, uzupełnienie wyniku, transfer | **A-01 – A-06** |
| `POST` | `/admin/mecze` | Dodanie nowego meczu do terminarza | **A-01** |
| `POST` | `/admin/mecze/{id}/wynik` | Wywołanie `SELECT wprowadz_wynik_meczu(%s, %s, %s)` | **A-02** |
| `POST` | `/admin/zawodnicy/{id}/transfer` | Aktualizacja `zawodnik.id_zespolu` | **A-03** |
| `POST` | `/admin/mecze/{id}/zdarzenia` | Dodanie gola / kartki do `zdarzenie_meczowe` | **A-05** |
| `POST` | `/admin/sync` | Ręczne uruchomienie importu z `premier-league 1.0.4` | ETL |

### 5.3. Uruchomienie aplikacji

```bash
export PGHOST=pascal.fis.agh.edu.pl
export PGDATABASE=4novytskyi
export PGUSER=4novytskyi
uvicorn app.main:app --reload
```

Dokumentacja interaktywna API będzie dostępna pod adresem `http://127.0.0.1:8000/docs`, a strona główna z tabelą pod `http://127.0.0.1:8000/`.