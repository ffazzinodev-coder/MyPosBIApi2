📋 Schema Completo del Processo di Refresh
FASE 1: Preparazione e Configurazione
Caricamento Configurazione (fetchFullConfiguration)
Legge da Supabase biapi_configurations
Ottiene: base_url, auth_url, org_identifier, loc_ref_blacklist, etc.
Caricamento Token (fetchToken)
Legge da Supabase biapi_tokens
Ottiene il token di accesso più recente per la configurazione
FASE 2: Raccolta Locations e Preload
Fetch Location References (fetchLocationRefs)
Chiama Oracle BI API getLocationDimensions
Applica blacklist (filtra location escluse)
Raccoglie tutti i locRef attivi e i nomi delle location
Preload Timestamps (loadCurUTCMap)
Legge da Supabase daily_sales_cache_getguestchecks
Carica i cur_utc (timestamp) esistenti per tutte le location (chunked in gruppi di 200)
Serve per il parametro changedSinceUTC nelle chiamate Oracle
FASE 3: Chiamate Oracle API (Parallele)
Fetch Guest Checks (TaskGroup parallelo)
Per ogni location, chiama Oracle BI API getGuestChecks
Usa changedSinceUTC per ottenere solo dati incrementali
Implementa retry con backoff esponenziale (max 3 tentativi)
Aggiorna progress bar in tempo reale
Raccoglie tutti i risultati in memoria
FASE 4: Elaborazione Dati
Aggregazione KPI
Filtra i guest check validi (cancelFlag == false)
Calcola sales totali (chkTtl) e numero tickets per location
Aggiorna UI con dati live durante l'elaborazione
FASE 5: Scrittura Database (Chunked)
Merge con Cache Esistente
Legge la cache esistente da Supabase per le location modificate
Merge dei nuovi guest checks con quelli esistenti (evita duplicati per guestCheckId)
Rimuove guest checks con importo <= 0
Bulk Upsert in Chunks
Scrive su Supabase daily_sales_cache_getguestchecks in chunk da 25 elementi
Progress bar mostra "Scrittura DB" con chunk corrente (es. "2/5")
Gestisce errori per chunk singoli senza bloccare gli altri
Salvataggio Aggregati
Scrive su Supabase daily_sales_cache_bylocref
Salva i totali aggregati in formato JSONB
Una singola riga per org/date/configuration
Caratteristiche Chiave del Sistema:
Concorrenza: TaskGroup con 32 connessioni HTTP parallele
Resilienza: Retry automatico per errori di rete/5xx
Incrementale: Usa changedSinceUTC per evitare ricaricamenti completi
Progress Reporting: UI sempre aggiornata con stato corrente
Error Tolerance: Fallimenti singoli non bloccano l'intero processo
Chunked Operations: Database writes in piccoli batch per performance
Questo è esattamente il flusso che vedi nella UI con "Preparazione..." → progress bar → "Scrittura DB" → completamento!