---
name: quizparty-quiz
description: Scrivere quiz per QuizParty, la piattaforma di quiz della scuola, e importarli con le sue API. Formato JSONC, domande a risposta singola, multipla e aperta, risposta accettabile a punti per la valutazione automatica, immagini, prova a vuoto e anteprima per lo studente. Da usare ogni volta che il docente chiede di preparare, generare, correggere o importare un quiz o delle domande per QuizParty.
metadata:
  version: "1.0.0"
---

# Scrivere quiz per QuizParty

Il docente ti chiede un quiz. Tu lo scrivi in JSONC, lo provi a vuoto, lo importi in QuizParty e gli dai il
collegamento all'anteprima per lo studente. Domande, opzioni e risposte accettabili sono in italiano.

Qui ci sono il formato e le regole per scrivere bene; le API e il token sono descritti in `GET /api/agenti.md`.
Lavori con le API direttamente, da un computer della rete della scuola: il token sta nella variabile d'ambiente
`QP_TOKEN`, l'indirizzo di QuizParty (`$QP` negli esempi) è quello che il docente ti ha dato. Se invece hai gli
strumenti di QuizParty attraverso MCP (per esempio nella Chat Marconi), usa quelli: formato e regole sono gli stessi.

## Il percorso

1. **Chiarisci la richiesta.** Argomento, classe, numero e tipo di domande, punteggio totale. Se il docente non li
   ha detti, proponi valori ragionevoli e scrivili prima di cominciare.
2. **Scrivi il file** `<titolo>.jsonc` nella cartella di lavoro, così il docente lo può rileggere.
3. **Prova a vuoto** (permesso `quiz`):
   `POST /api/teacher/snapshots` con `{"jsonc": "<testo del file>", "dry_run": true}`.
   Un errore di formato risponde `400`; con `dry_run` niente viene scritto. Leggi `warnings` nella risposta e
   correggi ogni avviso prima di andare avanti (vedi «Avvisi» sotto).
4. **Importa**: la stessa richiesta senza `dry_run`. La risposta ha l'`id` del quiz.
   Per correggere lo stesso quiz usa `PUT /api/teacher/snapshots/{id}`: `POST` ne crea uno nuovo.
5. **Controlla**: `GET /api/teacher/snapshots/{id}/preview` restituisce il quiz come lo vede lo studente.
6. **Consegna al docente**: titolo, numero di domande, punteggio totale e due collegamenti:
   `<indirizzo>/teacher/snapshots/{id}/student-preview` (anteprima per lo studente) e
   `<indirizzo>/teacher/snapshots/{id}` (editor). Il quiz non arriva agli studenti finché il docente non crea e
   avvia una sessione.

## Il formato

JSONC è JSON con i commenti `//`. La radice ha `title` e `questions`:

```jsonc
{
  "title": "3AI – Percorsi relativi in HTML",
  "questions": [
    {
      "id": 1,
      "type": "single",                 // una sola risposta giusta
      "text": "Da `pagine/progetti.html`, quale percorso apre `sito/index.html`?",
      "options": ["`index.html`", "`../index.html`", "`/index.html`", "`pagine/index.html`"],
      "correct": 1,                     // indice dell'opzione giusta, contando da 0
      "weight": 1
    },
    {
      "id": 2,
      "type": "multiple",               // più risposte giuste
      "text": "Quali attributi indicano un file da caricare?",
      "options": ["`href`", "`src`", "`alt`", "`class`"],
      "correct": [0, 1],
      "weight": 2
    },
    {
      "id": 3,
      "type": "open",
      "text": "In `pagine/progetti.html` il link `href=\"index.html\"` non funziona. **Quale file cerca il browser?** **Come si corregge?**",
      "options": [],
      "acceptable": "Punti chiave, ognuno vale metà: 1) cerca `sito/pagine/index.html`, che non esiste; 2) la correzione è `href=\"../index.html\"`. La sola correzione, senza il file cercato, vale metà del punto 1.",
      "weight": 2
    }
  ]
}
```

| Campo | Che cosa |
|---|---|
| `id` | unico nel quiz, numero o testo |
| `type` | `single`, `multiple` oppure `open` |
| `text` | il testo della domanda, in Markdown |
| `options` | per le chiuse: testi, oppure `{"text": "…", "image": "nome.png"}`; per le aperte `[]` |
| `correct` | `single`: l'indice dell'opzione giusta, da 0; `multiple`: l'elenco degli indici giusti |
| `acceptable` | per le aperte: la risposta accettabile, a punti (vedi sotto) |
| `weight` | i punti della domanda; se manca vale 1 |
| `question_image` | un'immagine sopra la domanda, per nome di file |

Un campo che non è in questa tabella viene ignorato e segnalato come `UNKNOWN_FIELD`, con il nome probabile.

**Testo nelle stringhe JSON.** A capo si scrive `\n`; ogni `\` va scritta doppia, quindi una formula LaTeX
`$\frac{1}{2}$` diventa `"$\\frac{1}{2}$"`. Il codice va tra backtick, un blocco di codice tra tre backtick con il
linguaggio: `"```python\nprint(1)\n```"`. Formule con `$…$` nel testo e `$$…$$` su una riga a sé. L'HTML scritto
nel testo si mostra com'è, senza essere eseguito: se l'argomento sono i tag, mettili comunque tra backtick.

## Domande chiuse

- Le domande chiuse e le loro opzioni arrivano a ogni studente **in ordine diverso**, e le aperte stanno in fondo.
  Quindi niente «tutte le precedenti», «nessuna delle precedenti», «la A e la C»: non hanno senso.
- `single`: una sola opzione giusta. Le sbagliate devono essere plausibili, cioè errori che uno studente farebbe
  davvero, e di lunghezza e forma simili alla giusta.
- `multiple`: ogni opzione giusta scelta vale `weight` diviso il numero di giuste; ogni sbagliata scelta toglie
  `weight` diviso il numero di sbagliate; il minimo è zero. Metti almeno un'opzione sbagliata.
- Evita le doppie negazioni e le opzioni che si escludono per la sola forma.

## Domande aperte: la risposta accettabile

Le aperte le valuta un modello, che confronta la risposta dello studente con la risposta accettabile **punto per
punto** e somma i punti. Più la risposta accettabile è una griglia chiara, più i voti sono coerenti.

1. **Chiedi le parti nella domanda** («Perché? Come si evita?»): ogni punto della griglia risponde a qualcosa
   che lo studente ha letto nella domanda.
2. **Punti chiave numerati, ognuno con il suo valore**, che sommati fanno la domanda intera:
   `Punti chiave, ognuno vale metà: 1) … 2) …`, oppure `un quarto`, oppure `vale 1 punto su 4`.
3. **Un concetto per punto.** Se vuoi il perché, mettilo nel punto: chi dà la risposta senza spiegarla prende metà.
4. **Scrivi il credito parziale quando non è ovvio**: `chi dice solo X prende metà del punto 2`. Altrimenti un
   punto vale intero, metà o zero.
5. **Elenca le alternative accettate**: due modi equivalenti di scrivere lo stesso codice sono entrambi giusti.
6. **Il formato esatto conta solo se lo chiedi** («rispetta esattamente il formato»); altrimenti contano la
   logica e il contenuto, non spazi, virgolette o impaginazione.
7. **Peso = numero di parti**: 2 parti, `"weight": 2`; 4 parti, `"weight": 4`. Così i voti cadono su punti interi
   o mezzi.
8. **Scrivila anche per lo studente.** Se il docente pubblica i risultati con la risposta accettabile, lo
   studente la legge com'è: niente note per il correttore.
9. **Termini tecnici italiani in uso**, nella domanda e nella risposta accettabile: il modello li riprende nelle
   motivazioni. Una Promise *si risolve* o *viene rifiutata*, non «si mantiene». Dove si usa l'inglese, lascialo
   (*callback*, *hash*).

Una domanda aperta su un solo concetto, con peso 1, può avere una risposta accettabile senza punti numerati.

## Immagini

Un'immagine si cita **per nome di file**: `"question_image": "circuito.png"` nella domanda, e `"image"` in
un'opzione: `{"text": "questo", "image": "schema-b.png"}`. Al salvataggio il nome diventa l'indirizzo da cui
QuizParty serve l'immagine (`/images/<docente>/<quiz>/<nome>`).

- **Formati e limiti:** png, jpg, jpeg, gif, webp, svg, riconosciuti dal contenuto; 25 MB per immagine, 50 immagini
  e 100 MB per richiesta. Nomi di lettere, cifre, `.`, `_`, `-`, fino a 100 caratteri, che iniziano con una
  lettera o una cifra.
- **Prepararle:** per schemi, grafici, circuiti, alberi di cartelle conviene disegnarle tu in **SVG**: leggere,
  nitide a ogni dimensione, modificabili. Per foto e screenshot usa png o jpg ridotti a una larghezza ragionevole
  (circa 1200 px bastano). Ogni immagine deve servire alla domanda: lo studente la vede accanto al testo.
- **Accessibilità:** descrivi nel testo della domanda quello che serve capire dell'immagine, se non è ovvio dal
  contesto: chi non la vede bene deve poter rispondere.

**Quiz nuovo con immagini.** Una richiesta `multipart/form-data` a `POST /api/teacher/snapshots`: campo `jsonc` con
il testo, un campo `images` per ogni file. Prima con `dry_run=true`, poi senza. In alternativa un campo `bundle`
con uno zip che contiene il `.jsonc` e le immagini.

```bash
curl -s -H "Authorization: Bearer $QP_TOKEN" -F "jsonc=<quiz.jsonc" -F "dry_run=true" \
  -F "images=@circuito.png" -F "images=@schema-b.svg" "$QP/api/teacher/snapshots"
```

È tutto o niente: un'immagine citata che manca (`IMAGE_MISSING`, con domanda, campo e nome) o non valida
(`IMAGE_INVALID`) dà `422 IMPORT_INVALID` e niente viene scritto, anche nella prova a vuoto. La risposta elenca per
ogni immagine citata l'indirizzo finale (`images`).

**Quiz già esistente.**

| Operazione | Richiesta |
|---|---|
| elencare le immagini (nome, tipo, dimensione, indirizzo) | `GET /api/teacher/snapshots/{id}/images` |
| aggiungere o **sostituire** un'immagine | `POST /api/teacher/snapshots/{id}/images`, multipart, campo `file`. Lo stesso nome sostituisce (`replaced: true`) e le domande che la citano mostrano la nuova |
| eliminarne una | `DELETE /api/teacher/snapshots/{id}/images/{nome}` |
| eliminarle tutte | `POST /api/teacher/snapshots/{id}/images/clear` |
| correggere il testo del quiz | `PUT /api/teacher/snapshots/{id}` con `{"jsonc": "…"}`: le immagini già caricate restano e i nomi si risolvono su quelle; nella stessa richiesta multipart se ne possono aggiungere |

Per cambiare un'immagine senza toccare le domande, caricala con **lo stesso nome**. Per sostituirla con un nome
nuovo, carica la nuova, correggi il JSONC con `PUT` e poi elimina la vecchia.

**Controllo.** Ogni indirizzo restituito deve rispondere `200` con il tipo giusto
(`curl -s -o /dev/null -w "%{http_code} %{content_type}" "$QP/images/…"`), e
`GET /api/teacher/snapshots/{id}/preview` deve mostrare le immagini dove te le aspetti.

**Quando non si può.** Mentre il quiz è in una sessione attiva, quiz e immagini non si cambiano
(`409 SNAPSHOT_IN_USE`). Se un collega ha il quiz aperto nell'editor, `409 QUIZ_LOCKED` dice chi: aspetta, non
riprovare a forza. Per non sovrascrivere il lavoro altrui, leggi il quiz con `GET /api/teacher/snapshots/{id}` e
salva con `"base_revision": <revision letta>`: se nel frattempo è cambiato la risposta è `409 QUIZ_CHANGED`.

## Avvisi

La prova a vuoto e l'importazione restituiscono `warnings`. Correggili tutti, oppure spiega al docente perché
uno resta:

| Codice | Che cosa significa |
|---|---|
| `UNKNOWN_FIELD` | un campo che il formato non conosce, ignorato; `message` dice il nome probabile |
| `OPEN_NO_ACCEPTABLE` | una domanda aperta senza risposta accettabile: il modello non ha niente con cui confrontare |
| `ACCEPTABLE_NO_POINTS` | una domanda aperta con peso maggiore di 1 senza punti chiave numerati |
| `CLOSED_NO_CORRECT` | una domanda chiusa senza risposta giusta valida |
| `CORRECT_OUT_OF_RANGE` | un indice in `correct` che non corrisponde a nessuna opzione |

## Prima di consegnare

- Ogni domanda ha un `id` diverso e il `type` giusto.
- Ogni chiusa ha `correct` valido; ogni aperta ha la risposta accettabile a punti, con peso uguale al numero di parti.
- La somma dei pesi è il punteggio totale che il docente voleva.
- La prova a vuoto non dà errori né avvisi da correggere.
- Hai dato al docente il collegamento all'anteprima, e gli hai detto che cosa controllare: le risposte accettabili
  e le opzioni sbagliate, che sono la parte che un docente deve rileggere.
