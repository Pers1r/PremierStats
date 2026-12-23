# Plan wykonania projektu: PremierStats (7 dni, cel: pewne 4,0)

**Cel:** Zbudowanie w pełni działającej, przetestowanej aplikacji webowej (FastAPI + Jinja2 + PostgreSQL + ETL z `premier-league==1.0.4`) oraz kompletnej dokumentacji PDF spełniającej **100% wymagań na poziomy 3,0 i 4,0** z przedmiotu Bazy danych 1 (BD1).\
**Zakres bezpieczeństwa (świadoma decyzja):** Zostajemy **bez uwierzytelniania i ról w bazie danych**. Autoryzacja jest wymagana dopiero na poziom 5,0, a termin uzgodnienia rozszerzenia (11.12.2026) już minął. Aplikację uruchamiamy lokalnie do prezentacji i wyraźnie opisujemy ten wybór jako ograniczenie zakresu w dokumentacji oraz `README.md`.\
**Grupa docelowa planu:** Junior Developer / Stażysta (każde zadanie rozbite na małe, konkretne kroki z kryteriami ukończenia DoD).\
**Środowisko lokalne:** PostgreSQL 15+ zarządzany przez **pgAdmin 4**, Python 3.11+.\
**Termin końcowy oddania na UPeL:** **19.01.2027, 23:59** (paczka: kod aplikacji + skrypty SQL z danymi przykładowymi + dokumentacja PDF według wzoru prowadzącego).

---

## Punkt startowy (co już masz)

* Utworzoną strukturę katalogów (`app/`, `app/templates/`, `sql/`, `requirements.txt`).
* Repo Git z `.gitignore` (ignoruje `venv/`, `__pycache__/`, `.env`).
* Lokalną bazę `premierstats` w pgAdmin 4 i działający plik `.env`.
* Pierwszą działającą wersję `app/db.py` (z context managerem `get_connection()`).

---

## Dzień 1: Porządki w `app/db.py` i przebudowa schematu `sql/schema.sql`

**Cel dnia:** Mieć wyczyszczone `app/db.py` oraz docelowy, w 100% polski schemat bazy danych pod wymagania **3,0 i 4,0** — z nowymi widokami (`GROUP BY`, `ROLLUP`/`GROUPING SETS`, `HAVING`) oraz wyzwalaczami pilnującymi spójności **między tabelami**.

### Zadanie 1.1: Kosmetyka w `app/db.py` (PEP 8 + bezpiecznik przed `rollback()`)

1. Otwórz `app/db.py` i usuń nieużywany import `import os`.
2. Ułóż importy w standardowej kolejności PEP 8:
   * Najpierw biblioteka standardowa (`from contextlib import contextmanager`),
   * pusta linia,
   * dopiero potem biblioteki zewnętrzne (`dotenv`, `psycopg2`).
3. Wyrównaj wszystkie wcięcia wewnątrz funkcji do **4 spacji** (wcześniej było 5 spacji i 3 spacje przed `conn.close()`). Usuń zbędny przecinek na końcu w `psycopg2.connect(cursor_factory=RealDictCursor)`.
4. W bloku `except Exception:` dodaj sprawdzenie `if not conn.closed:` przed wywołaniem `conn.rollback()`. Dzięki temu zerwane połączenie nie przykryje pierwotnego błędu z bazy.
5. **Test dymny w terminalu:** Uruchom krótkie polecenie Pythona z głównego katalogu projektu, które otworzy `with get_connection() as conn:` i pobierze rekordy z tabeli `pozycja`. Sprawdź, czy dostajesz listę słowników bez błędów.

### Zadanie 1.2: Polskie nazwy i dodatkowe ograniczenia integralności w `sql/schema.sql`

Wymaganie na **3,0** wymaga polskich nazw obiektów bazodanowych. Popraw `sql/schema.sql` zanim napiszesz ETL i HTML (potem byłoby dużo więcej przerabiania):

1. Zmień angielskie nazwy kolumn na polskie:
   * `external_id` → `id_zewnetrzne` (w tabelach `zespol`, `zawodnik`, `mecz`).
   * `logo_url` → `adres_logo` (w tabeli `zespol`).
2. Zmień angielskie kody pozycji w tabeli słownikowej `pozycja` na polskie:
   * `GK` → `BR` (*Bramkarz*)
   * `DEF` → `OB` (*Obrońca*)
   * `MID` → `PO` (*Pomocnik*)
   * `FWD` → `NA` (*Napastnik*)
3. Zmień nazwę widoku `v_admin_mecze_do_uzupelnienia` na czysto polską, np. `v_mecze_do_uzupelnienia`.
4. Dołóż brakujące ograniczenia `UNIQUE` i `CHECK`:
   * W tabeli `mecz`: unikalność pary drużyn w ramach sezonu `UNIQUE (id_sezonu, id_gospodarza, id_goscia)` — zablokuje przypadkowe dodanie tego samego spotkania dwa razy.
   * W tabeli `zdarzenie_meczowe`:
     * `CHECK (id_asystenta IS NULL OR id_asystenta <> id_zawodnika)` — zawodnik nie może asystować samemu sobie.
     * `CHECK (id_asystenta IS NULL OR typ IN ('gol', 'karny'))` — nie można przypisać asysty do żółtej/czerwonej kartki ani gola samobójczego.

### Zadanie 1.3: Nowe widoki raportowe z różnymi wariantami `GROUP BY` i `HAVING` (wymaganie 4,0)

Obecne widoki nie używają `HAVING`. Zostaw `v_tabela_ligowa` oraz `v_kibic_najlepsi_strzelcy`, a dodatkowo dopisz **co najmniej 2–3 nowe widoki analityczne**:

1. **`v_skuteczni_zawodnicy`** (przykład klasycznego `GROUP BY` + `HAVING`):
   * Złącz `zawodnik`, `zespol`, `pozycja` i `wystep`.
   * Pogrupuj po zawodniku i zespole.
   * Użyj `HAVING`, np. pokaż wyłącznie zawodników, którzy rozegrali minimum 1 mecz i zdobyli co najmniej 1 bramkę lub asystę (np. `HAVING COUNT(w.id_meczu) >= 1 AND (SUM(w.gole) + SUM(w.asysty)) >= 1`).
2. **`v_statystyki_sezon_zespol_pozycja`** (przykład wielopoziomowego grupowania `GROUP BY ROLLUP` albo `GROUPING SETS`):
   * Policz sumę goli, asyst, minut i żółtych kartek na różnych poziomach ogólności: dla każdej pozycji w klubie, podsumowanie całego klubu oraz podsumowanie całego sezonu.
   * To idealnie realizuje punkt „różne warianty `GROUP BY`” (materiał z Lab04).
3. **`v_zespoly_czyste_konta` lub `v_ofensywa_zespolow`** (przykład `GROUP BY` + `HAVING` na wielu agregatach):
   * Oprzyj na widoku `v_tabela_ligowa` albo tabeli `mecz` (tylko `status = 'zakonczony'`).
   * Użyj `HAVING`, np. wyświetl zespoły mające przynajmniej 1 czyste konto lub średnio ponad 1,5 zdobytej bramki na mecz.

### Zadanie 1.4: Wyzwalacze i funkcje pilnujące spójności **między tabelami** (wymaganie 4,0)

Dotychczasowy trigger `waliduj_wynik_meczu` sprawdzał tylko to, co i tak pilnują `CHECK`-i na tabeli `mecz`. Zostaw funkcję `wprowadz_wynik_meczu` i dołóż reguły, których zwykły `CHECK` nie potrafi wykonać:

1. **Decyzja projektowa o transferach (zapisz ją później w dokumentacji PDF!):**
   * Jeśli zawodnik zmienia klub w trakcie sezonu, trigger sprawdzający przynależność na podstawie aktualnego `zawodnik.id_zespolu` mógłby blokować historyczne mecze.
   * Wybierz jedno proste rozwiązanie: albo dopisz w `wystep` opcjonalną kolumnę `id_zespolu_w_meczu` (z FK do `zespol`), albo w ramach projektu zakładamy walidację względem aktualnej kadry i wyraźnie zaznaczamy to w dokumentacji.
2. **Trigger walidujący przynależność i status meczu** (na `wystep` oraz `zdarzenie_meczowe` — `BEFORE INSERT OR UPDATE`):
   * Sprawdź, czy mecz ma status `'zakonczony'` lub `'w_trakcie'` (nie można wpisać goli dla meczu `'zaplanowany'` ani `'przelozony'`).
   * Sprawdź, czy `id_zawodnika` (oraz `id_asystenta`, jeśli nie jest `NULL`) należy do gospodarza albo gościa tego meczu. Jeśli nie — rzuć `RAISE EXCEPTION` z czytelnym polskim komunikatem.
3. **Trigger synchronizujący `zdarzenie_meczowe` → `wystep`** (`AFTER INSERT OR DELETE`):
   * Kiedy dodasz lub usuniesz zdarzenie meczowe (gol, karny, żółta/czerwona kartka, asysta), wyzwalacz automatycznie utworzy wiersz w `wystep` (jeśli go jeszcze nie ma) i zaktualizuje odpowiednie liczniki (`gole`, `asysty`, `zolte_kartki`, `czerwona_kartka`).
   * Dzięki temu ranking strzelców (`v_kibic_najlepsi_strzelcy`) zawsze będzie zgodny z osią czasu meczu.
4. **Dodatkowa funkcja biznesowa `przenies_zawodnika(p_id_zawodnika, p_nowy_zespol)`:**
   * Sprawdza, czy zawodnik i nowy zespół istnieją oraz czy nowy zespół różni się od obecnego. Jeśli wszystko gra, aktualizuje `zawodnik.id_zespolu` i zwraca polski komunikat tekstowy.

### Weryfikacja (DoD) Dnia 1

* W **pgAdmin 4** wyczyść/odtwórz schemat `public` i wykonaj cały nowy plik `sql/schema.sql` (F5).
* Sprawdź w drzewku po lewej: 8 tabel, wszystkie nowe i stare widoki, funkcje, triggery oraz 4 polskie rekordy w `pozycja` (`BR`, `OB`, `PO`, `NA`).
* Wykonaj w Query Tool 1 ręczny test negatywny (np. dodanie zdarzenia do zaplanowanego meczu) i potwierdź, że trigger rzuca czytelny wyjątek.

---

## Dzień 2: Skrypt ETL (`app/etl_sync.py`) i plik `sql/dane_przykladowe.sql`

**Cel dnia:** Mieć zautomatyzowany import danych z biblioteki `premier-league==1.0.4` oraz niezależny plik SQL pozwalający odtworzyć bazę **bez internetu** podczas oceny.

### Zadanie 2.1: Poznanie struktury danych z `premier-league==1.0.4`

1. W terminalu (z aktywnym `venv`) uruchom Pythona albo krótki skrypt testowy.
2. Sprawdź, jakie klasy/metody udostępnia `premier_league` i w jakiej formie zwraca nazwy drużyn, wyniki meczów, pozycje oraz strzelców.
3. Na kartce lub w komentarzu na górze `etl_sync.py` zanotuj mapowanie pól z biblioteki na Twoje polskie kolumny (`id_zewnetrzne`, `adres_logo`, `BR`/`OB`/`PO`/`NA`).

### Zadanie 2.2: Implementacja idempotentnego `app/etl_sync.py`

1. Napisz funkcję `sync_all()` korzystającą z `with get_connection() as conn:` z modułu `app/db.py`.
2. Ładuj dane ściśle w kolejności kluczy obcych:
   1. **Sezon:** np. `2025/26` z `ON CONFLICT (nazwa) DO NOTHING`.
   2. **Stadiony i Zespoły:** używaj `ON CONFLICT (id_zewnetrzne) DO UPDATE`.
   3. **Zawodnicy:** mapuj pozycje na polskie kody `BR`/`OB`/`PO`/`NA` i ładuj z `ON CONFLICT (id_zewnetrzne) DO UPDATE`.
   4. **Mecze:** pamiętaj o `status`, nieujemnych bramkach dla zakończonych meczów oraz unikalności `(id_sezonu, id_gospodarza, id_goscia)`.
   5. **Występy / Zdarzenia:** jeśli biblioteka nie udostępnia pełnych składów i minut, załaduj te dane bezpiecznie tylko dla znanych zawodników i meczów zakończonych.
3. Uruchom `python -m app.etl_sync` **dwa razy z rzędu** — za drugim razem nie mogą pojawić się błędy ani duplikaty.

### Zadanie 2.3: Utworzenie niezależnego pliku `sql/dane_przykladowe.sql`

Wymagania na BD1 zakładają oddanie skryptów SQL umożliwiających odtworzenie bazy na innym komputerze bez zależności od zewnętrznego API.

1. Utwórz plik `sql/dane_przykladowe.sql` zawierający kompletne polecenia `INSERT INTO ...`.
   * Możesz wyeksportować dane w pgAdmin 4 (prawy klik na bazę → Backup / albo wygenerować inserty) i ręcznie je uzupełnić.
2. Upewnij się, że **każda z 8 tabel** ma sensowne dane testowe:
   * Co najmniej **2 sezony** (np. `2024/25` jako archiwalny i `2025/26` jako aktywny) — dzięki temu zadziała przełącznik sezonów i **Historia spotkań**.
   * Kilka klubów ze stadionami i pełniejszymi kadrami.
   * Mecze zarówno `zakonczony`, jak i `zaplanowany` (żeby widok `v_mecze_do_uzupelnienia` miał co pokazać!).
   * Rekordy w `wystep` oraz `zdarzenie_meczowe` (gole, karne, asysty, żółte i czerwone kartki).

### Weryfikacja (DoD) Dnia 2

* W **pgAdmin 4** wyczyść bazę, wgraj wyłącznie `sql/schema.sql`, a następnie `sql/dane_przykladowe.sql`.
* Otwórz podgląd (`View/Edit Data → All Rows`) dla każdego widoku (łącznie z nowymi widokami `GROUP BY`/`HAVING`/`ROLLUP`) — wszystkie muszą zwracać poprawne, niepuste wyniki.

---

## Dzień 3: Szkielet FastAPI, polskie UI (`base.html`), Tabela, Kolejki i Raporty

**Cel dnia:** Uruchomić serwer WWW z czystym, w pełni polskim interfejsem oraz widokami głównymi i osobną stroną raportów analitycznych.

### Zadanie 3.1: `app/main.py` i układ `app/templates/base.html`

1. Zainicjuj aplikację `FastAPI` oraz `Jinja2Templates(directory="app/templates")`.
2. W `base.html` podepnij lekki framework CSS z CDN (np. Bootstrap 5 albo PicoCSS), aby nie pisać setek linii własnego CSS.
3. Utwórz górny pasek nawigacji wyłącznie z polskimi etykietami:
   * **Tabela** (`/`)
   * **Kolejki** (`/kolejka/1`)
   * **Strzelcy** (`/strzelcy`)
   * **Porównanie** (`/porownanie`)
   * **Historia spotkań** (`/historia-spotkan`)
   * **Raporty** (`/raporty`)
   * **Słowniki** (`/slowniki`)
   * **Zarządzanie** (`/admin`)
4. Zdefiniuj blok `{% block content %}{% endblock %}`.

### Zadanie 3.2: Tabela ligowa (`GET /` → `tabela.html`) i kolejki (`GET /kolejka/{nr}` → `kolejka.html`)

1. **`GET /`**:
   * Pobierz listę sezonów z tabeli `sezon` (przełącznik sezonu).
   * Obsłuż parametry `sezon_id: int | None = None` oraz `sort: str = "punkty"`.
   * Odpytaj `v_tabela_ligowa` z parametryzowanym SQL (`%s`). Do sortowania użyj białej listy w Pythonie (`if sort == "czyste_konta": ...`) — nigdy nie wklejaj surowego tekstu z URL do `ORDER BY`.
   * W `tabela.html` wyświetl pozycję (`loop.index`), link do `/druzyny/{id_zespolu}` oraz kolumny M, W, R, P, GZ, GS, +/-, CK, Pkt.
2. **`GET /kolejka/{nr}`**:
   * Zwaliduj, czy `nr` mieści się w zakresie `1–38` (inaczej `404` lub `400`).
   * Połącz `mecz` z dwoma aliasami tabeli `zespol` (gospodarz i gość).
   * W `kolejka.html` wyświetl nawigację po kolejkach (`1..38`) oraz listę spotkań z linkami do `/mecze/{id_meczu}`.

### Zadanie 3.3: Strona raportów analitycznych (`GET /raporty` → `raporty.html`)

1. Pobierz dane z wszystkich nowych widoków utworzonych w Dniu 1 (`v_skuteczni_zawodnicy`, `v_statystyki_sezon_zespol_pozycja`, `v_zespoly_czyste_konta` / `v_ofensywa_zespolow`).
2. W `raporty.html` umieść każdy raport w osobnej karcie z krótkim polskim opisem (co raport liczy i jaki warunek `HAVING` / typ grupowania stosuje). Dzięki temu żaden widok w bazie nie będzie „martwy”.

### Weryfikacja (DoD) Dnia 3

* Uruchom `uvicorn app.main:app --reload`.
* Strony `/`, `/kolejka/1` i `/raporty` otwierają się bez błędów i wyświetlają polskie dane z PostgreSQL.

---

## Dzień 4: Przeglądanie wszystkich pozostałych tabel i widoki Kibica

**Cel dnia:** Spełnić wymóg **przeglądania danych dla wszystkich 8 tabel** w aplikacji oraz ukończyć wszystkie widoki tylko do odczytu dla Kibica.

### Zadanie 4.1: Pozostałe widoki Kibica

1. **Profil drużyny (`GET /druzyny/{id_zespolu}` → `druzyna.html`):**
   * Dane zespołu i stadionu (`LEFT JOIN stadion`). Jeśli ID nie istnieje → zwróć `HTTPException(status_code=404)`.
   * Kadra zespołu (`zawodnik` + `pozycja`, sortowanie wg pozycji i numeru).
   * Terminarz i wyniki tego klubu (`id_gospodarza = %s OR id_goscia = %s`).
2. **Ranking strzelców (`GET /strzelcy` → `strzelcy.html`):**
   * Parametry `min_gole: int = 0` oraz `q: str = ""`.
   * Zapytanie do `v_kibic_najlepsi_strzelcy` z `gole >= %s` oraz `nazwisko ILIKE %s` (`f"%{q}%"`).
3. **Szczegóły meczu (`GET /mecze/{id_meczu}` → `mecz.html`):**
   * Nagłówek z wynikiem, datą i kolejką.
   * Tabela występów z `wystep` (minuty, gole, asysty, kartki).
   * Oś czasu z `zdarzenie_meczowe` (`ORDER BY minuta ASC`) lub czytelny komunikat „Brak zarejestrowanych zdarzeń”.
4. **Porównanie zawodników (`GET /porownanie?z1=&z2=` → `porownanie.html`):**
   * Dwie listy rozwijane z zawodnikami i porównanie sum z `wystep` obok siebie.
5. **Historia spotkań (`GET /historia-spotkan?t1=&t2=` → `historia_spotkan.html`):**
   * Dwie listy rozwijane z zespołami; pokaż wszystkie mecze między nimi we wszystkich sezonach.

### Zadanie 4.2: Przeglądanie słowników i występów (`GET /slowniki` → `slowniki.html`)

Aby użytkownik mógł podejrzeć zawartość **każdej** z 8 tabel z poziomu przeglądarki:

1. Na stronie `/slowniki` wyświetl trzy schludne tabele:
   * **Sezony** (`sezon`)
   * **Stadiony** (`stadion`)
   * **Pozycje** (`pozycja`)
2. Dodaj czwartą sekcję (lub osobną zakładkę `/wystepy`): podgląd tabeli **`wystep`** z prostym filtrem po meczu lub nazwisku zawodnika.

### Weryfikacja (DoD) Dnia 4

* Przeklikaj każdą pozycję z górnego menu.
* Potwierdź, że z przeglądarki możesz obejrzeć dane ze **wszystkich 8 tabel** (`sezon`, `stadion`, `pozycja`, `zespol`, `zawodnik`, `mecz`, `wystep`, `zdarzenie_meczowe`) bez żadnego błędu `500`.

---

## Dzień 5: Kompletny Panel Zarządzania (wprowadzanie danych dla wszystkich 8 tabel)

**Cel dnia:** Spełnić wymóg **formularzy wprowadzania danych dla wszystkich tabel** (z wzorcem PRG — Post/Redirect/Get kodem `303` i bezpiecznym wyświetlaniem komunikatów po polsku).

### Zadanie 5.1: Strona główna panelu (`GET /admin` → `admin.html`)

1. Pobierz z bazy listy potrzebne do pól `<select>`: `sezon`, `stadion`, `pozycja`, `zespol`, `zawodnik`, `mecz` oraz widok `v_mecze_do_uzupelnienia`.
2. Pogrupuj formularze w czytelne sekcje (np. akordeon lub siatka kart):
   * *Słowniki i infrastruktura* (sezon, stadion, pozycja)
   * *Kluby i kadra* (zespół, nowy zawodnik, edycja i transfer zawodnika)
   * *Mecze i statystyki* (nowy mecz, wynik meczu, występ, zdarzenie meczowe)
   * *Synchronizacja ETL*
3. Obsłuż wyświetlanie `?msg=...` (sukces) oraz `?err=...` (błąd z bazy). **Nie wyłączaj domyślnego escapowania HTML w Jinja2** (nie używaj filtra `| safe` na parametrach z URL!).

### Zadanie 5.2: Endpointy `POST` dla wszystkich 8 tabel

W każdym endpoincie łap `psycopg2.Error`, przekierowuj z powrotem na `/admin?err=...` (`status_code=303`), a przy sukcesie na `/admin?msg=...`:

 1. `POST /admin/sezony` — dodanie rekordu do `sezon` (nazwa, rok_start, czy_aktywny).
 2. `POST /admin/stadiony` — dodanie rekordu do `stadion` (nazwa, miasto, pojemnosc).
 3. `POST /admin/pozycje` — dodanie rekordu do `pozycja` (kod, nazwa).
 4. `POST /admin/zespoly` — dodanie drużyny do `zespol` (nazwa, skrot, id_stadionu, adres_logo).
 5. `POST /admin/zawodnicy` — **dodanie nowego zawodnika** do `zawodnik` (brakowało w starym planie!).
 6. `POST /admin/zawodnicy/{id}` — edycja zawodnika (pozycja, numer koszulki, narodowość, data urodzenia).
 7. `POST /admin/zawodnicy/{id}/transfer` — wywołanie funkcji `SELECT przenies_zawodnika(%s, %s)`.
 8. `POST /admin/mecze` — dodanie nowego meczu do `mecz`.
 9. `POST /admin/mecze/{id}/wynik` — wywołanie `SELECT wprowadz_wynik_meczu(%s, %s, %s)`.
10. `POST /admin/wystepy` — **dodanie / aktualizacja występu** w `wystep` (`INSERT ... ON CONFLICT (id_zawodnika, id_meczu) DO UPDATE`).
11. `POST /admin/mecze/{id}/zdarzenia` — dodanie zdarzenia do `zdarzenie_meczowe` (pamiętaj, by pustą wartość pola „Asystent” `""` zamienić w Pythonie na `None` → `NULL` w bazie).
12. `POST /admin/sync` — ręczne uruchomienie `sync_all()` z `etl_sync.py`.

### Weryfikacja (DoD) Dnia 5

* Z poziomu przeglądarki dodaj co najmniej po jednym poprawnym rekordzie do każdej z 8 tabel.
* Sprawdź w **pgAdmin 4**, że wszystkie rekordy trafiły do bazy, a widoki (`v_tabela_ligowa`, ranking strzelców i raporty `HAVING`) od razu się przeliczyły.

---

## Dzień 6: Testowanie ograniczeń, triggerów, bezpieczeństwa i UX

**Cel dnia:** Udowodnić, że walidacje siedzą **w bazie danych**, a nie tylko w HTML, i wyłapać wszelkie niedoróbki przed przygotowaniem PDF-a.

### Zadanie 6.1: Ręczne testy przypadków brzegowych (z aplikacji i z Query Tool)

Przetestuj poniższe scenariusze (zapisuj sobie zrzuty ekranu z komunikatami błędów — przydadzą się do dokumentacji PDF!):

* Dodanie meczu drużyny samej ze sobą → czytelny błąd z bazy, brak ekranu `500`.
* Próba dodania duplikatu tego samego meczu w tym samym sezonie → blokada `UNIQUE`.
* Ujemna liczba bramek (`-1`) albo kolejka `99` → blokada `CHECK`.
* Próba wpisania `wystep` lub `zdarzenie_meczowe` dla meczu o statusie `zaplanowany` → blokada z triggera.
* Próba wpisania zawodnika spoza obu drużyn danego meczu → blokada z triggera.
* Asystent taki sam jak strzelec albo asystent podany przy żółtej kartce → blokada `CHECK`.
* Dodanie gola w `zdarzenie_meczowe` → potwierdź, że w `wystep` i na `/strzelcy` liczba goli wzrosła automatycznie.
* Wpisanie w wyszukiwarkę strzelców frazy `' OR 1=1 --` → parametryzacja chroni przed SQL Injection.
* Wejście na `/druzyny/99999` oraz `/mecze/99999` → odpowiedź `404`.

### Zadanie 6.2: Polerowanie API i interfejsu

1. Otwórz `http://127.0.0.1:8000/docs` i sprawdź, czy trasy mają sensowne polskie opisy.
2. Wyróżnij wizualnie strefy w tabeli ligowej (np. miejsca 1–4 i 18–20).
3. Przejrzyj wszystkie szablony `.html` i upewnij się, że nie zostały żadne przypadkowe angielskie teksty.

### Weryfikacja (DoD) Dnia 6

* Cała lista testowa przechodzi bez nieobsłużonego błędu w logach `uvicorn`.

---

## Dzień 7: Dokumentacja PDF (10/40 pkt), `README.md` i próba generalna

**Cel dnia:** Przygotować kompletną, pewną paczkę do wysłania na UPeL przed **19.01.2027, 23:59**.

### Zadanie 7.1: Czyszczenie kodu i `README.md`

1. Usuń zbędne `print()`, zakomentowany kod testowy i sprawdź, czy w żadnym pliku (poza lokalnym `.env`) nie ma haseł.
2. Zaktualizuj `requirements.txt` i napisz krótkie, rzeczowe `README.md`:
   * Jak utworzyć bazę w pgAdmin 4 i uruchomić `sql/schema.sql` oraz `sql/dane_przykladowe.sql`.
   * Jak skonfigurować `.env` i (opcjonalnie) uruchomić `python -m app.etl_sync`.
   * Jak wystartować `uvicorn app.main:app --reload` i pod jakimi adresami są główne widoki.
   * Krótka notka, że projekt celuje w poziom **4,0** i celowo działa lokalnie bez uwierzytelniania.

### Zadanie 7.2: Dokumentacja PDF według `Projekt: wzór dokumentacji`

Pamiętaj, że dokumentacja to **10 z 40 punktów** (25% całej oceny):

1. Pobierz z UPeL plik **`Projekt: wzór dokumentacji`** i ułóż dokładnie takie same rozdziały.
2. Dołącz do dokumentu:
   * Aktualny diagram ERD (z nowymi polskimi nazwami!).
   * Opis wszystkich 8 tabel, kluczy obcych i ograniczeń `CHECK`/`UNIQUE`.
   * Opis widoków (w tym wyjaśnienie, gdzie i po co użyłeś `HAVING` oraz `ROLLUP`/`GROUPING SETS`).
   * Opis funkcji i wyzwalaczy (w tym Twoja decyzja odnośnie walidacji przy transferach).
   * Zrzuty ekranu najważniejszych widoków, raportów i panelu zarządzania.
   * Krótką sekcję z dowodami testów negatywnych (błędy z triggerów i `CHECK`-ów).
   * Sekcję ograniczeń: brak autoryzacji / ról bazodanowych (zakres 4,0).

### Zadanie 7.3: Próba generalna od zera (symulacja oddania)

1. Zrób test na świeżej bazie: wykonaj wyłącznie `sql/schema.sql` + `sql/dane_przykladowe.sql` (bez internetu i bez ETL!).
2. Odpal `uvicorn app.main:app --reload` i przeklikaj cały scenariusz prezentacji (tabela → kolejka → profil drużyny → strzelcy → raporty → słowniki → panel zarządzania).
3. Przygotuj krótkie odpowiedzi na pytania z obrony:
   * Czym różni się `CHECK` od wyzwalacza?
   * Gdzie i dlaczego użyłeś `HAVING` (a nie `WHERE`)?
   * Jak działa parametryzacja zapytań SQL w `psycopg2`?
   * Jak dodałbyś role i uprawnienia, gdyby projekt miał wejść na poziom 5,0 lub na produkcję?
4. Zatwierdź wszystko w Git (`git status`, `git add .`, `git commit -m "Release v1.0 - PremierStats (poziom 4.0)"`) i spakuj paczkę do wysłania na UPeL.

### Weryfikacja (DoD) Dnia 7

* Aplikacja uruchamia się od zera wyłącznie z lokalnych plików SQL.
* Spełnione są wszystkie wymagania z progów **3,0 i 4,0**.
* Gotowy plik PDF dokładnie odpowiada wzorowi prowadzącego.