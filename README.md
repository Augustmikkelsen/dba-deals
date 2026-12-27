# DBA deal finder

Takes the ads DBA already sends you (push notifications, and the daily annonceagent email),
recognises design furniture from the title, compares the price with other ads for the same
model, and tells you about the cheap ones. Runs on your own server. It uses no AI model and
never visits dba.dk itself.

    DBA app -> iPhone shortcut -> Upstash (message queue) <- your R server -> alert on your phone

Your server only makes outgoing connections. Nothing has to be opened on it.

## 1. Message queue (Upstash)

1. Create a free account at https://upstash.com and a Redis database in an EU region.
   Do not add a payment card: that moves the database to a paid plan.
2. In the database's REST section, copy the URL and the token (not the read-only one).

Why Upstash: the free plan allows 500.000 commands a month. 100 notifications an hour plus a
check every 15 seconds uses about 320.000 at most. The free ntfy.sh server allows 250 messages a
day and keeps them for 12 hours, which is too little here.

- **Who can read the messages:** only someone with your token, and Upstash as the host. They hold
  the annonceagent name, ad title and price, for a few seconds.
- **If your server is off:** messages wait on Upstash until it is back, and are removed only after
  they are saved.
- **Duplicates:** the same title and price on the same day counts once, also when it comes from two
  annonceagenter. Two different ads with identical title and price that day also count as one.

## 2. Your server

1. In RStudio: File > New Project > Version Control > Git, with your home folder `~` as the parent, so
   that you have `~/dba-deals`. Later updates: Pull in the Git tab. `.Renviron` and `data/` are never
   committed.
2. In R: `install.packages(c("curl", "jsonlite", "xml2", "DBI", "RSQLite", "stringi", "httr2"))`
3. `cd ~/dba-deals && cp .Renviron.example .Renviron && chmod 600 .Renviron`, then replace
   the two UPSTASH lines in `.Renviron` with the two lines Upstash shows. Keep them out of chats and email.
4. `Rscript phone_token.R` prints a separate key for the iPhone, which can add messages but not
   read or delete them. If it fails, the normal token works on the phone too, but gives anyone
   who gets hold of it full access to the queue.
5. For an alert on your phone: install the ntfy app, subscribe to a long random topic name, and
   put that name after `DBA_NTFY_TOPIC=` in `.Renviron`. Only finds are sent. Anyone who knows
   the name can read them.
6. Start it. `crontab -e`, then add this line. It starts the bot, and restarts it if it stops:

       * * * * * cd ~/dba-deals && mkdir -p data && flock -n data/watch.lock Rscript run.R watch >> run.log 2>&1

   To collect once by hand instead, run `Rscript run.R`, or source `run.R` in RStudio.
   After changing `.Renviron` or `settings.R`, stop the running copy: `pkill -f "run.R watch"`.
   Cron starts a new one within a minute.

## 3. The iPhone (needs iOS 27)

Spanish names are given where Apple's Spanish guide confirms them. The other names are English
and may read differently on your phone.

1. Update the phone to iOS 27.
2. Open **Atajos** (Shortcuts). Go to **Automatización** and tap **+**.
3. Choose the **Notification** trigger, tap the app field and choose **DBA**. Leave the filters
   for title, subtitle and message empty. Tap **Siguiente** if it is shown.
4. Add the action **Obtener contenido de URL** (Get Contents of URL). As URL, type your Upstash URL
   followed by `/rpush/dba`, for example `https://your-database.upstash.io/rpush/dba`
5. Tap **Mostrar más** and set:
   - Method: `POST`
   - Headers: add one. Key `Authorization`, value `Bearer ` followed by the iPhone key
     (one space after Bearer)
   - **Solicitar cuerpo** (Request Body): `JSON`, with two text fields:
     - `title`: the notification variable, then tap it and pick the title
     - `body`: the notification variable, then tap it and pick the body
6. Turn off "Confirm Before Run" if it is shown, tap **Listo**, and make sure the automation is on.
7. Lock the phone and wait for the next DBA notification. `tail run.log` on the server should show a
   new line. If it only works when the phone is unlocked, look for "Allow Running When Locked"
   in the shortcut's privacy settings.

## Set up the daily email (optional)

1. **Gmail filter.** Create a label named `DBA`. Open one alert email, choose the three dots,
   then "Filter messages like these". Tick "Skip the Inbox", "Apply the label: DBA" and
   "Never send it to Spam".
2. **App password.** Turn on 2-Step Verification, then create a password at
   https://myaccount.google.com/apppasswords. It opens the whole mailbox, so keep it on the
   server only. Put it in `.Renviron`.
3. Try one saved alert ("Show original", "Download original"): `Rscript check_mail.R alert.eml`
4. That is all: the running bot checks the mailbox once an hour.

## Results

Open `data/deals.html`, or `data/deals.csv` in R. `run.log` has one line per run.

## Trash

With `trash_when_saved = TRUE` in `settings.R`, an alert goes to Gmail's trash once its listings
are saved. Gmail deletes it for good after 30 days. Alerts the script could not read stay under
the label, with a copy in `data/unread/`. Leave it FALSE until `check_mail.R` looks right.
Reading an alert marks it as read.

## How a deal is found

- `models.csv` has one row per model. `include` and `exclude` are regular expressions matched
  against the lower-case title without punctuation (æ = ae, ø = oe, å = aa).
- Cushions, posters, copies, reserved, wanted and broken items are dropped.
- Ads for a single item between `floor` and `ceiling` form the price history. These limits
  are starting guesses, so adjust them to what you know.
- Estimated profit = 85% of the median asking price - price - 300 kr. transport.
  An ad is listed when that is at least 500 kr. and 25% of the cost.
- Only the ad's own title is matched, never the name of your annonceagent.
- **Worth a look** lists ads up to 3.000 kr. that name a maker in `makers.csv` but no known model,
  and cheap ads for a known model that has no price history yet.
- A model needs 8 comparable ads before it is judged. To start sooner, put what you think a
  normal asking price is in `ref_price`.

## Limits

- Deals from notifications link to a search for the title. Tapping the original notification is quicker.
- It compares asking prices, because dba.dk does not show what things sold for.
- It reads titles only. A seller who writes "gammel stol" about a Y-stol is missed.
- For sets it cannot always tell a price per piece from a price for all. The "Check" column says so.
