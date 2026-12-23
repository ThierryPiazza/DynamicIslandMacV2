# Dynamic Island per Mac

Dynamic Island porta nella parte superiore dello schermo un pannello compatto per controllare la musica, tenere a portata di mano i file e accedere a strumenti utili durante il lavoro.

L’interfaccia passa da una vista compatta, che mostra le attività in corso, a un pannello espanso con diverse sezioni.

## Come funziona

Apri l’isola con un clic oppure configura l’apertura al passaggio del mouse nelle impostazioni. Premi **Control + Option + Spazio** per espandere o richiudere l’isola e **Control + Command + Spazio** per nasconderla del tutto o ripristinarla. Puoi attivare le due scorciatoie separatamente in Impostazioni → Generali.

Una volta aperta, seleziona una delle schede per accedere alle sue funzioni. Puoi scegliere quali schede mostrare, modificarne l’ordine e impostare quella da aprire automaticamente.

## Funzionalità

### Scorrimento del mouse

In **Impostazioni → Generali** puoi attivare **Inverti scorrimento del mouse**. L’opzione inverte entrambi gli assi della rotellina a scatti in tutte le app mentre Dynamic Island è in esecuzione. I gesti del trackpad, l’inerzia e i dispositivi che inviano scorrimento continuo mantengono il verso originale. Se macOS richiede un’autorizzazione, apri **Privacy e sicurezza → Accessibilità** e abilita Dynamic Island.

### Musica e contenuti multimediali

Visualizza le informazioni del contenuto in riproduzione e accedi ai controlli multimediali.

La vista compatta può mostrare copertina, titolo e avanzamento della riproduzione. Il rilevamento dei contenuti dipende dall’app o dal browser utilizzato e dalle autorizzazioni disponibili.

Per Zen è disponibile un [ponte sperimentale tramite add-on e Native Messaging](Extensions/ZenTimeline/README.md),
con installazione separata. Trasmette timeline e copertina direttamente dal video;
la prova completa dentro Zen resta da eseguire. I controlli dell’Island sono
disabilitati per questa sorgente diretta: usare quelli del browser.

### Shelf

La shelf è uno spazio in cui tenere i file a portata di mano.

Trascina i file nell’isola per aggiungerli e accedervi rapidamente. Puoi aprirli con l’app associata, mostrarli nel Finder o copiarne il percorso.

Nelle impostazioni puoi scegliere se conservare gli elementi della shelf tra un avvio e l’altro. I file devono rimanere disponibili nella loro posizione: se vengono spostati o eliminati, il collegamento potrebbe non funzionare.

### Spazio su disco

Apri **Stats → Analizza** oppure **Spazio su disco…** dal menu. Scegli un disco locale o una cartella per vedere quali contenuti occupano più spazio. Il grafico mostra fino a tre livelli alla volta. Puoi esplorare i settori, risalire con il pulsante centrale e mostrare i file nel Finder. La scansione avviene in locale, è annullabile e non modifica i file.

Usa il **Cestino** sulla riga di un elemento o spunta più voci nella stessa cartella. La finestra di conferma mostra i percorsi e lo spazio stimato. I percorsi di sistema, la Libreria personale e le cartelle con errori di lettura sono protetti. Il grafico si aggiorna dopo l’operazione. I file nel Cestino occupano ancora spazio finché non lo svuoti.

Per rimuovere un’app apri **Applicazioni** nell’analizzatore e chiudila prima di procedere. Per una copia registrata univoca e con firma verificata, la ricerca propone soltanto le cartelle dell’utente in `~/Library/Caches` e `~/Library/Logs` con nome identico all’identificativo dell’app. Ogni voce è facoltativa e parte deselezionata. Non vengono cercati documenti, preferenze, dati di Application Support o contenitori condivisi. L’analizzatore non sorveglia le rimozioni eseguite nel Finder.

Il totale stima i blocchi occupati dai file leggibili. I collegamenti simbolici vengono ignorati e i collegamenti fisici allo stesso file sono conteggiati una volta. Permessi, cloni APFS, snapshot e dati di sistema possono causare differenze rispetto allo spazio occupato riportato dal Mac.

### Esplorazione dei file

Naviga tra le cartelle direttamente dal pannello, cerca i file per nome e aprili con l’applicazione predefinita.

La ricerca può essere limitata alla cartella corrente oppure estesa alle sottocartelle tramite Spotlight. I risultati di Spotlight dipendono dall’indicizzazione di macOS.

### Appunti

Accedi alla cronologia degli appunti raccolta dall’app per ritrovare e riutilizzare rapidamente i contenuti copiati.

### Note e promemoria

Scrivi note e gestisci elementi da ricordare senza allontanarti dal pannello.

L’integrazione con Promemoria richiede le relative autorizzazioni di macOS.

### Timer e Pomodoro

Avvia un timer oppure utilizza le sessioni Pomodoro per alternare concentrazione e pause.

Puoi seguire l’avanzamento dell’attività anche dalla vista compatta dell’isola.

## Personalizzazione

Dalle impostazioni puoi:

- Scegliere il colore di accento e l’opacità.
- Ridurre le animazioni.
- Configurare l’apertura con clic, passaggio del mouse o entrambi.
- Regolare il ritardo di apertura al passaggio del mouse.
- Mostrare, nascondere e riordinare le schede.
- Scegliere i contenuti da visualizzare nella modalità compatta.
- Selezionare lo schermo su cui visualizzare l’isola.
- Abilitare l’avvio automatico all’accesso al Mac.

## Installazione

1. Apri la pagina [Releases](https://github.com/ThierryPiazza/DynamicIslandMacV2/releases).
2. Scarica `Dynamic-Island.zip` dalla versione più recente.
3. Estrai l’archivio e segui le indicazioni contenute in `LEGGIMI.txt`.
4. Avvia Dynamic Island e configura le opzioni che preferisci.

La distribuzione attuale è firmata ad hoc e non notarizzata da Apple: macOS potrebbe mostrare un avviso al primo avvio.

## Aggiornamenti

L’app integra un sistema di aggiornamento basato su Sparkle.

Per controllare se è disponibile una nuova versione, apri:

**Impostazioni → Generali → Aggiornamenti → Controlla aggiornamenti…**

Puoi anche abilitare la ricerca automatica degli aggiornamenti. Quando viene trovata una nuova versione, l’app propone il download e l’installazione.

Le versioni precedenti all’integrazione del sistema di aggiornamento richiedono un primo aggiornamento manuale.

## Autorizzazioni e apertura dei file

Alcune integrazioni possono richiedere autorizzazioni di macOS, ad esempio per interagire con altre applicazioni o accedere ai promemoria.

I file vengono aperti tramite le applicazioni associate in macOS. I controlli di sicurezza del sistema rimangono attivi: un file scaricato da Internet potrebbe richiedere una conferma prima dell’apertura.

## Requisiti

- macOS 14.6 o successivo.
- Mac con processore Intel o Apple Silicon.
