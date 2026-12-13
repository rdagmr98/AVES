# AVES Tecnici (aves_currency) — Flutter App

Repo app: `rdagmr98/AVES` | Repo dati: `rdagmr98/aves-data`
Vault Obsidian: `C:\Users\Gianmarco\ObsidianVault\AVES Corsi\AVES Tecnici.md`

## Release workflow
Deploy solo web: il push su main avvia `deploy.yml` (GitHub Actions). Nessuna cartella android, quindi niente APK.
```
git add lib/...
git commit -m "..."
git push origin main   ← autorizzato, sempre senza chiedere
```

## Architettura
- Flutter app: "Gestione Currency Manutentori e Equipaggi"
- Stack: `go_router` + `flutter_riverpod` + `provider`
- `GhDbService`: singleton, GitHub API REST, AES-CBC PII; scritture in coda ottimistica non bloccante (cache subito, PUT in background, coalescing per file, retry con backoff, `pendingSaves`/`saveError`), `refresh()` incrementale (listing + solo file con sha diverso)
- DB: `rdagmr98/aves-data`

## Schermate
| Cartella | Contenuto |
|----------|-----------|
| `screens/auth/` | login |
| `screens/dashboard/` | home |
| `screens/activities/` | `my_activities_screen.dart`, `add_activity_screen.dart`, `pta_screen.dart` |
| `screens/admin/` | gestione utenti |
| `screens/profile/` | profilo utente |

## Servizi
| Servizio | Ruolo |
|----------|-------|
| `currency_service.dart` | calcola currency manutentori/equipaggi |
| `activity_service.dart` | CRUD attività svolte |
| `pta_service.dart` | gestione PTA (Part Task Trainer / attività specifiche) |
| `p66_service.dart` | Part-66 qualifiche |
| `report_service.dart` | generazione report |
| `notification_service.dart` | notifiche scadenze |
| `gh_db_service.dart` | GitHub API, cache, SHA versioning |
| `crypto_service.dart` | AES-CBC encrypt/decrypt PII |
| `flight_semester.dart` | currency volo T a semestri di calendario (funzione pura, test in `test/flight_semester_test.dart`) |
| `hours_format.dart` | ore salvate decimali, inserite/mostrate h:mm (`parseHours`: `1:35`/`1.35`/`1h35`, solo cifre = minuti); widget `widgets/hours_field.dart` |
| `name_format.dart` | forma canonica nomi: Nome = iniziale maiuscola, COGNOME = maiuscolo (applicata in `GhDbService.saveUsers`) |
| `merge_user_rows.dart` | setter righe utente con soft delete (`active: false` + `updated_at`), conserva `created_at` = assegnazione |
| `currency_history.dart` | perdite currency ricavate dalle attività (`currencyLosses`, puro); seminari: GO solo con NAM e MHF entrambi validi (`seminarTypeExpiries`, `seminarCovers`); categoria B1.3/B2 con `catCovers` (nullo = tutte); storico in `CurrencyService.getCurrencyHistory` / `getFlightCurrencyHistory` |
| `password_reset.dart` | funzioni pure del reset: password temporanea, ricerca della riga del richiedente (test in `test/password_reset_test.dart`) |
| `widgets/currency_event_tile.dart` | riga dello storico currency (manutenzione e volo) |
| `widgets/flight_course_dialog.dart` | `registerFlightCourse`: corso volo T/capacità, per la T i voli del corso contano per il semestre |
| `widgets/activity_edit_dialog.dart` | dialog unico di modifica attività in attesa (manutenzione, volo, TOB, seminari), da Valida e dashboard privilegi admin; `insertMaintenanceActivity`/`insertSeminar`/`insertFlight` = inserimento admin già validato dalla scheda; `confirmAction` = conferma condivisa |

## Modelli
- `user_models.dart`: utente + abilitazioni
- `activity_models.dart`: attività, ore, tipologia
- `reference_models.dart`: elicotteri, capacità (TOB capabilities)

## STATO SESSIONE — aggiornato 2026-12-13
- 2026-12-13 (47): varianti MDS come tipi distinti (`aves-data` `8a83fca`): 6 = AH-129C, nuovi 15 RH206A, 16 AW129A, 17 AW129D, 18 CH47C; licenze AH-129/CH-47 sulla variante della MAML (riga in più dove ne riporta due). Miniature per tutte le varianti e per UC-228, VC-180A, SM-1019, RQ-7C (`06d6c41`, crediti in `assets/CREDITS.md`): `aw129a`/`ch47c` = i ritagli vecchi. Vault `AVES Corsi/Tecnici varianti MDS come tipi distinti 2026-12-13.md`. Poi tutte le miniature rifatte con rembg `birefnet-general` (pattini interi, niente ombre; `04a951d`), vault `AVES Corsi/Tecnici miniature rifatte con BiRefNet 2026-12-13.md`. MDS anche a video ovunque (`b3c6f99`): campo dei modelli `helicopterMds` = `name` di `helicopterTypes`, `code` solo per miniature e colori.
- 2026-12-13 (46): home tecnico a tutto schermo con miniature (`c10ae0f`, `88c1fb3`); indietro nativo: dalla dashboard esce, dalle sezioni torna alla dashboard. Filtro Licenza per sola categoria su tutte le licenze (`allLicenses`, `_otherRows` fuori scope solo con filtro Licenza), sezione «Macchine» che conta anche le macchine solo su licenza (`9b0196b`). Tipi 11 DO228, 12 P180, 13 SM1019, 14 SHADOW e 157 licenze dalla sezione XII delle MAML (`aves-data` `3b2942f`). Nomi dei tipi = MDS (`aves-data` `6effc70`), `_mds` tolta (`3d930fd`). Vault `AVES Corsi/Tecnici filtro categoria e macchine dalle MAML 2026-12-13.md`.
- 2026-12-11 (45): campi AMC 66.A.20(b)2 sulla manutenzione: `livello` (Linea/Base) e `ruolo` (Eseguita/Supervisionata/Rilasciata, più di uno separati da ', ') in `maintenance.json`, due domande nell'inserimento dopo i privilegi, chip nel dialog di modifica (`choices` in `activity_edit_dialog.dart`), `amcLabel` in card, Valida e dashboard privilegi. Attività vecchie senza: null. Non nell'inserimento admin a squadre (`insert_activity_admin_screen.dart`). Seminari validati = formazione nel 20% P-66 (`p66Days(seminars:)`).
- 2026-12-10 (44): regola scritta nel MdQ nuovo P4-02 (91 giornate, 20% = 18 giornate correlate, D-P3-02 e lettera Brigata tolti dal manuale). App: 8 voci «Altro» con quelle dell'AMC (istruttore, corso, pianificazione), «Controllo degli equipaggiamenti di missione» = ispezione, conta come manutenzione (`usefulMaintenanceKind` in `currency_rules.dart`); etichette `BigChoice` a 3 righe. Vault `AVES Corsi/Tecnici regola P-66 6 mesi in 2 anni fonti.md`.
- 2026-12-10 (43): P-66 alla lettera (`bcbfa0a`): 91 giornate utili in 2 anni (oggi: 26 sett. x 3,5 della AER(EP).DT-2019-024 per analogia), «Altro» max 20%, OJT iniziale esente 2 anni, riallineamenti esclusi; regole pure `p66Days`/`p66Expiry`/`p66TypeExperience` in `currency_rules.dart` (anche seminari spostati lì), test `test/p66_rules_test.dart`. CSL con `p66:` segue lo switch, Report P-66 tolto. Registro timbri con timbro disegnato (`_stampMark` in `csl_pdf.dart`), filtro Timbro in dashboard. MO certificata AER(EP).P-2005: niente AMC 145.A.35. Vault `AVES Corsi/Tecnici criterio currency MdQ o P-66 2026-12-10.md`.
- 2026-12-10 (42): una sola dashboard Admin CSL con criterio currency MdQ/P-66 (`47e25eb`): con P-66 lo stato riga = `P66UserData.asCurrency` (`p66_service.dart`, `forUser`), scheda con i mesi coperti, Registro D-P3-02 e Report P-66 in navigazione, `admin_p66_dashboard.dart` e `/admin/p66` tolti. La dashboard admin importa `dart:html`: screenshot solo dalla demo (`&p66=1`) con Playwright + Edge. Vault `AVES Corsi/Tecnici criterio currency MdQ o P-66 2026-12-10.md`.
- 2026-12-10 (41): tolto il pulsante «Le mie attività» dalla home (le card currency aprono `/activities/my`); `my_activities_screen.dart` con le `TypeTile` (nuovo `selected`) e le card dell'inserimento, lista e card condivise in `widgets/sent_activity.dart`; test `test/my_activities_render_test.dart` (dati via `MockClient` + `GhDbService().init`). C.S.L. 04/12 importata (`aves-data` `aac9686`). Vault `CAAE/Giro 10-12 C.S.L. 04-12 e lettera privilegi O.J.T. 169.md`.
- 2026-12-08 (40): inserimento attività passo passo a tutto schermo (una domanda per schermata, risposta in `Expanded` che riempie l'altezza; `widgets/easy_input.dart`: `BigChoices(fill:)`, `DayPicker` Oggi + calendario, `HoursWheel` circolare), ingresso con attività in attesa e validate, riepilogo dopo l'invio; timbri B1/B2 a cerchio 100-899, solo A quadrato 900-999. Telefono dell'utente alto circa 900 dp: provare lì, non solo a 760. Stile riportato alla home da un giro di Neon (`62432b1`). Ventaglio del + = `showGeneralDialog` con velo a tutto schermo e le stesse `TypeTile` dell'ingresso (`widgets/radial_add_button.dart`). Render: `test/render_helpers.dart` (`loadTestFonts`, `saveShot`), `test/radial_render_test.dart`. Test della schermata vera: `test/add_activity_render_test.dart` (finto `AuthProvider`, `authProvider` in `providers/auth_provider.dart`, stub `services/web_notification_stub.dart`). Vault `AVES Corsi/Tecnici inserimento a tutto schermo e scorta 100 timbri 2026-12-08.md`.
- 2026-12-08 (39): un timbro per persona (forma della categoria più alta), `fullName` = «Nome COGNOME» con `sortKey` per ordinare per cognome, un solo pulsante «Impostazioni» in admin privilegi, Nome COGNOME. Vault `AVES Corsi/Tecnici timbro unico inserimento facile Nome COGNOME 2026-12-08.md`.
- 2026-12-08 (38): timbri personali MdQ P4-04 (`services/timbro.dart`, `widgets/stamp_widget.dart`, registro `services/stamp_register.dart` su `db/timbri.json`, sezione `widgets/stamp_admin_section.dart`, PDF «Registro timbri»); scheda utente admin a sezioni; carrozzelle (`db/aircraft.json`, card in Impostazioni) e rotella ore. Vault `AVES Corsi/Tecnici timbri registro e inserimento guidato 2026-12-08.md`.
- 2026-12-06 (37): dashboard utente con due sole card currency (`ec03a08`): manutenzione e volo. Il TOB contiene la T; TOB scaduto con semestre fatto → «Volo T» verde con pillola «TOB NO GO» (`alert` su `_CurrencyCard`). Card GO ad anello grande (`a5130e5`). Vault `AVES Corsi/Corsi recuperi compatti e TOB Tecnici 2026-12-06.md`.
- 2026-11-29 (36): Certifying Staff List = Annesso 1 del nuovo MdQ (`services/csl_pdf.dart`, puro): sezioni UT (licenza C) → U.O. → altro, N. per persona, categoria/licenza/tipo/GO/scadenza minima, header con stemma e «Pag. x di y», intestazione colonne e legenda su ogni foglio, firma Responsabile unico. Una persona = blocco `Inseparable`. Niente grado (cambia nel tempo, richiesta utente 29/11); tipi con designazione MDS (dal 13/12 è il `name` di `helicopterTypes`). Regole currency pure in `currency_rules.dart`. Da riga di comando: `dart run --packages=.dart_tool/package_config.json tool/csl.dart <aves-data/db> <out.pdf>`. Mancano nel modello: UT titolare/sostituto, sezioni dell'Annesso come U.O.
- 2026-11-21 (35): attività tecniche senza privilegio (tipo «Altro»: studio manuali, ricambi, PCPA, documentazione, equipaggiamenti di missione) per tutti, validate da admin, in `useful_acts.json` (`UsefulActivity`). Contano solo per P-66 (`p66_service`) e registro D-P3-02 (`useful_days`), mai in `maintenance.json` (privilegio nullo = tutti i privilegi, rinnoverebbe la currency). Nota vault `AVES Corsi/Tecnici attività utili non privilegio P-66 2026-11-21.md`.
- 2026-11-20 (34): Annesso 19/11, privilegi = PDF (`annesso_sync.py` revoca da solo i privilegi assenti, `aves-data` `c51752f`). Scheda elicottero admin e profilo mostrano tutte le categorie, non solo la prima licenza (`e681893`).
- 2026-11-18 (33): matita in «Le Mie Attività» per le attività in attesa, stesse `edit*Activity` admin con `pendingOnly` (refresh + rifiuto se già validata, `e20fa7f`). Dati allineati all'Annesso 13/11 (solo Visone, `aves-data` `d45d638`). Nota vault `AVES Corsi/Tecnici modifica attività in attesa da utente 2026-11-18.md`.
- 2026-11-15 (32): viewer MAML, selettore vista riquadri/pagine a pillola con icone disegnate (`_ViewModeSwitch` in `widgets/maml_viewer.dart`) al posto del `SegmentedButton` con 8/2.
- 2026-11-14 (31): viewer MAML a 8 riquadri di default, centrati sull'inchiostro (`_quarters`), barra in basso con X a destra, admin (PC) rotella scorre e click zoom (`e88208c`).
- 2026-11-14 (30): MAML di tutti da `E:\LMAM_FIRMATE` (59 utenti, `aves-data` `f858799`, letti con agy hydrogen), viewer a 2 pagine o 8 riquadri e FAB MAML in basso a destra (`558c2c6`). Nota vault `AVES Corsi/Tecnici import scansioni MAML.md`.
- 2026-11-14 (29): MAML vista dentro l'app con pdf.js vendorizzato (`web/pdfjs/`, `widgets/maml_viewer.dart`, `b5b739b`), stampa solo admin, `MamlButton` in dashboard utente e nelle schede di `admin/priv`, `admin/crew`, `admin/p66`. Fac-simile di prova su Ardia (`aves-data` `34aad09`), da sostituire con la vera.
- 2026-11-14 (28): scansione MAML nel profilo e nel dettaglio utente admin (`widgets/maml_scan_panel.dart`, `services/maml_scan_service.dart`, `abb59ee`): l'utente carica, un admin approva o rifiuta. File cifrati in `aves-data/maml/`, indice `db/maml_scans.json`, 12 scansioni importate (`aves-data` `2401126`, script `aves-data/tools/import_maml.py`). Nota vault `AVES Corsi/Tecnici scansione MAML con verifica admin 2026-11-14.md`.
- 2026-11-11 (27): currency manutentiva = ultima attività + 6 mesi di calendario (`maintenanceExpiry`, `1492fe5`), volo/poligono restano in giorni; tipo OJT modificabile in «Attività validate». Dati a scadenza − 6 mesi e assegnazioni alla data OJT (`aves-data` `ad6f481`). Nota vault `AVES Corsi/Tecnici currency manutentiva 6 mesi di calendario 2026-11-11.md`.
- 2026-11-11 (26): dati allineati all'Annesso 10/11 con OJT per i nuovi privilegi (`aves-data` `758b636`, `7ca0f72`). Storico: un'assegnazione con OJT compare solo come OJT (`assignedByOjt`, `7424b98`). Nota vault `AVES Corsi/Tecnici import Annesso 10-11-2026 OJT nuovi privilegi.md`.
- 2026-11-09 (25): filtri admin, elicottero e privilegio (o ruolo equipaggio) valutati sulla stessa riga con `matchPairs` (`widgets/filter_panel.dart`, `ae24892`). Prima erano indipendenti: pre/post sul 206 passava il filtro 169. Nota vault `AVES Corsi/Tecnici filtri elicottero e privilegio sulla stessa riga 2026-11-09.md`.
- 2026-11-06 (24): registro giornate utili D-P3-02 (Em. 1 MdQ) precompilato per Admin CSL dalla Sezione P-66 (`useful_days.dart`, `3bfa853`). Audit chiuso: notifiche potate e cancellate come traccia (`d116366`), niente notifiche ai pre-registrati, avviso volo duplicato (`b922ccb`), subscription 404/410 rimosse da `notify.mjs` + step in `aves-data` `push.yml` (`21538df`). Nota vault `AVES Corsi/Tecnici registro giornate utili D-P3-02.md`.
- 2026-11-06 (23): audit, fix `75d43a3`: righe revocate fuori da `getMaintenanceCurrency`, notifiche di currency lette che non tornano più (`episode` = scadenza, `currencyNotificationSent`), tipo MTB, poligono MTB da `MDB_POLIGONO`. Poi MTB = 3 h a semestre + poligono (`75a9ef6`), stesso calcolo in dashboard, admin volo, storico, notifiche e PDF; legacy `getMdbCurrency` rimosso. Nota vault `AVES Corsi/Tecnici audit 2026-11-06.md`.
- 2026-11-06 (22): scheda admin volo, sezione «Voli validati» (voli e TOB) con modifica/elimina e «+ Volo» (`insertFlight`), `18ffad6`. `/admin/insert`: un'unica tab «Volo» con l'equipaggio a ruoli (T/MTB/TOB volo base/TOB per capacità) e la ricerca, tab singole rimosse (`8e5125f`). Prossimo: prova in produzione (nota vault `AVES Corsi/Tecnici admin volo modifica cancella e inserimento voli 2026-11-06.md`).
- 2026-11-06 (21): volo TOB senza capacità salvato in `tob_acts` con capacità nulla («Volo base», `2338cec`), non più in `flight.json`; riga di Ardia spostata (`aves-data` `3467674`). Trappola: le versioni vecchie vanno in errore su capacità nulla, prima deploy poi dati. Prossimo: prova in produzione (vedi hub vault).
- 2026-11-06 (20): 3 h a semestre anche per i TOB senza T (`68ca884`): `flight_t` in `getFullCurrency` e `admin_crew_dashboard` con T o TOB, storico idem. Rischio presa profilo per nome accettato dall'utente, privilegi richiedibili per i nuovi. Prossimo: verificare in produzione su un TOB, attivazione Scimonello.
- 2026-11-06 (19): registrazione dei pre-registrati per nome e cognome (`802f69b`): `_checkName` in `register_screen.dart`, `signUp(claimUserId:)`, privilegi in sola lettura col profilo agganciato. Scimonello riportato a pre-registrato (`aves-data` `16c6e11`). Prossimo: provarlo con Scimonello. Nota vault `AVES Corsi/Tecnici registrazione per nome e cognome 2026-11-06.md`.
- 2026-11-05 (18): scheda persona admin volo come admincsl (`_CrewRecordDialog`, `35261b4`). Voli TOB con ore che valgono per la T, TOB senza capacità, scadenze SMI/visita mansione nel profilo, precarico dei pre-registrati in `register_screen.dart` (invia solo le differenze). MDB→MTB solo nelle etichette. Niente più «Tutti i privilegi»: attività null espanse per privilegio (`aves-data` `c208554`), scadenza NAM/MHF nella scheda admincsl (`5ed152e`). Dati allineati all'Annesso 29/10 (`aves-data` `63d921d`). Nota vault `AVES Corsi/Tecnici volo TOB ore SMI e precarico pre-registrati 2026-11-05.md`.
- 2026-11-02 (17): categoria B1.3/B2 su privilegi e attività (`3e8d72d`). `license_type_id` è facoltativo, nullo = tutte. Il confronto passa solo da `catCovers` (`currency_history.dart`). Fabbri è allineato in `aves-data` `8e01146`. Nota vault `AVES Corsi/Tecnici categoria su privilegi e attività 2026-11-02.md`.
- 2026-10-30 (16): richiesta reset anche dal cambio password a login effettuato (`57cd246`): link nel dialog del profilo (nascosto agli admin) e in `/change-password`, via `AuthProvider.requestPasswordReset`. Provato nella demo (SnackBar ok), persistenza no.
- 2026-10-30 (15): reset password da admin e richiesta dal login (`f62a6db`). Gate `mustChangePassword` nel `redirect` di `lib/app.dart`, verso `/change-password`. Tasto `_resetPassword` nel dettaglio utente (`user_management_screen.dart`). Admin e pre-registrati esclusi. Persistenza non provata nella demo: da provare in produzione. Nota vault `AVES Corsi/Reset password admin e richiesta utente 2026-10-30.md`.
- 2026-10-27 (14): tastiera Android. Flutter web sostituisce il meta viewport, quindi `interactive-widget=resizes-content` va riapplicato su `flutter-first-frame` in `web/index.html`. Lì anche: body fermo a `scrollTop` 0 e blur del campo quando la tastiera si chiude, solo sui resize `isTrusted`. Seminari NAM+MHF entrambi per il GO (`ca1f806`). Nota vault `AVES Corsi/Tecnici tastiera Android fascia vuota 2026-10-27.md`.
- Screenshot solo con `lib/demo_main.dart` (escluso da git, MockClient, PUT scartate): mai avviare l'app in locale col PAT reale, `readPat` scrive anche.
- Deploy = solo web via GitHub Actions (`deploy.yml`): `flutter build apk` non applicabile (progetto senza cartella android). Storico sessioni precedenti nel vault (`AVES Corsi/AVES Tecnici.md`).
