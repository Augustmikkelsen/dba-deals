# Makes a separate key for the iPhone that can add notifications but not read or delete them.
# Rscript phone_token.R      Running it again replaces the old key.
options(dba.testing = TRUE); source("run.R", encoding = "UTF-8")
s <- settings
token <- upstash(s, list("ACL", "GENTOKEN", "iphone"))
invisible(upstash(s, list("ACL", "SETUSER", "iphone", "reset", "on", paste0(">", token), paste0("~", s$queue), "+rpush")))

# Check that the key can add a message, and nothing else
test <- "{\"title\":\"test\",\"body\":\"test\"}"
invisible(upstash(s, list("RPUSH", s$queue, test), token))
invisible(upstash(s, list("LREM", s$queue, "-1", test)))
can_read <- tryCatch({ upstash(s, list("LRANGE", s$queue, "0", "0"), token); TRUE }, error = function(e) FALSE)
if (can_read) stop("The new key can read the queue, which it should not. Do not use it.")
cat("Key for the iPhone:\n", token, "\n", sep = "")
