CREATE TABLE sezon (
    id_sezonu       SERIAL PRIMARY KEY,
    nazwa           VARCHAR(20) NOT NULL UNIQUE,   -- np. '2025/26'
    rok_start       SMALLINT    NOT NULL CHECK (rok_start BETWEEN 1992 AND 2100),
    czy_aktywny     BOOLEAN     NOT NULL DEFAULT FALSE
);

CREATE UNIQUE INDEX idx_jeden_aktywny_sezon ON sezon (czy_aktywny) WHERE czy_aktywny = TRUE;

CREATE TABLE stadion (
    id_stadionu     SERIAL PRIMARY KEY,
    nazwa           VARCHAR(100) NOT NULL UNIQUE,
    miasto          VARCHAR(80),
    pojemnosc       INTEGER CHECK (pojemnosc IS NULL OR pojemnosc > 0)
);

CREATE TABLE pozycja (
    id_pozycji      SERIAL PRIMARY KEY,
    kod             VARCHAR(5)  NOT NULL UNIQUE,   -- BR, OB, POM, NAP
    nazwa           VARCHAR(50) NOT NULL UNIQUE    -- Bramkarz, Obrońca, Pomocnik, Napastnik
);

CREATE TABLE zespol (
    id_zespolu      SERIAL PRIMARY KEY,
    id_zewnetrzne     VARCHAR(64) UNIQUE,            -- ID z biblioteki premier-league 1.0.4
    nazwa           VARCHAR(100) NOT NULL UNIQUE,
    skrot           VARCHAR(5) UNIQUE,             -- MCI, ARS, LIV
    id_stadionu     INTEGER REFERENCES stadion(id_stadionu) ON DELETE SET NULL,
    adres_logo        TEXT
);

CREATE TABLE zawodnik (
    id_zawodnika    SERIAL PRIMARY KEY,
    id_zewnetrzne     VARCHAR(64) UNIQUE,            -- ID z biblioteki premier-league 1.0.4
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
    id_zewnetrzne      VARCHAR(64) UNIQUE,           -- ID z biblioteki premier-league 1.0.4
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
    ),
    UNIQUE (id_sezonu, id_gospodarza, id_goscia)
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
                    CHECK (typ IN ('gol', 'karny', 'wolny','samobojczy', 'zolta_kartka', 'czerwona_kartka')),
    CHECK (id_asystenta IS NULL OR id_asystenta <> id_zawodnika),
    CHECK (id_asystenta IS NULL OR typ IN ('gol', 'karny', 'wolny'))

);

-- Indeksy wydajnościowe pod filtry FastAPI
CREATE INDEX idx_mecz_sezon_kolejka   ON mecz (id_sezonu, kolejka);
CREATE INDEX idx_mecz_zespoly         ON mecz (id_gospodarza, id_goscia);
CREATE INDEX idx_zawodnik_nazwisko    ON zawodnik (nazwisko);
CREATE INDEX idx_zawodnik_zespol      ON zawodnik (id_zespolu);
CREATE INDEX idx_zdarzenie_mecz       ON zdarzenie_meczowe (id_meczu, minuta);

-- Dane słownikowe
INSERT INTO pozycja (kod, nazwa) VALUES
('BR',  'Bramkarz'),
('OB', 'Obrońca'),
('POM', 'Pomocnik'),
('NAP', 'Napastnik')
ON CONFLICT (kod) DO NOTHING;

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
CREATE OR REPLACE VIEW v_mecze_do_uzupelnienia AS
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