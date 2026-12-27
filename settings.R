# Everything you are likely to tune lives here.
settings <- list(
  # Message queue on Upstash. Address and token are read from the .Renviron file.
  upstash_url   = Sys.getenv("UPSTASH_REDIS_REST_URL"),
  upstash_token = Sys.getenv("UPSTASH_REDIS_REST_TOKEN"),
  queue         = "dba",
  poll_seconds  = 15,         # 15 s is about 175.000 of the 500.000 free commands a month

  # Mailbox. User name and app password are read from the .Renviron file.
  imap_url      = "imaps://imap.gmail.com",
  mail_user     = Sys.getenv("DBA_MAIL_USER"),
  mail_password = Sys.getenv("DBA_MAIL_PASSWORD"),
  label         = "DBA",      # only mail under this Gmail label is ever read or moved
  max_mails     = 1000,       # per run
  # TRUE moves an alert to Gmail's trash (deleted there after 30 days) once its
  # listings are saved. Alerts that could not be read are always left in place.
  trash_when_saved = FALSE,

  # Direct link to each find: one DBA search per alert, never more than this. FALSE = never contact DBA.
  # Keep these within what you have agreed with DBA.
  find_links     = TRUE,
  links_per_hour = 20,
  link_pause     = 5,         # seconds before each lookup

  # What counts as a deal
  min_comps     = 8,     # need this many comparable ads, or a ref_price in models.csv
  comps_days    = 180,   # how far back comparable ads may go
  resale_factor = 0.85,  # expected sale price as a share of the median asking price
  cost_per_find = 300,   # DKK for petrol/transport per pickup
  min_profit    = 500,   # DKK
  min_margin    = 0.25,  # profit / total cost

  # "Worth a look": ads the bot cannot price but that name a known maker (makers.csv),
  # or a known model without enough price history yet
  look_min_price  = 50,    # DKK, skips "1 kr." placeholders
  look_max_price  = 3000,  # DKK, for makers. Models use twice their floor price.

  # Optional phone push through ntfy.sh. Empty = off. Anyone who knows the topic
  # name can read it, so choose a long random one.
  ntfy_topic    = Sys.getenv("DBA_NTFY_TOPIC"),

  data_dir      = "data",
  report_days   = 3      # the report lists deals found in the last days
)
