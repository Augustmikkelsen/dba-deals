# Ads worth a manual look: no verdict possible, but promising
find_looks <- function(got, judged, models, makers, s) {
  if (!NROW(got)) return(data.frame())
  got <- got[!is.na(got$price) & got$price >= s$look_min_price & !is_rejected(got$title), , drop = FALSE]
  out <- lapply(seq_len(nrow(got)), function(i) {
    a <- got[i, ]
    k <- which(mapply(function(inc, exc) matches_model(a$title, inc, exc), models$include, models$exclude))[1]
    if (!is.na(k)) {
      q <- quantity(a$title); if (is.na(q)) q <- 1L
      if (models$model[k] %in% judged || a$price / q > 2 * models$floor[k]) return(NULL)
      why <- paste0(models$model[k], ", no price history yet")
    } else {
      t <- normalise(a$title)
      hit <- makers$maker[vapply(makers$pattern, function(p) has(t, p), logical(1))]
      if (!length(hit) || a$price > s$look_max_price) return(NULL)
      why <- hit[1]
    }
    data.frame(id = a$id, title = a$title, price = a$price, why = why, url = item_url(a$id, a$title), stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, out)
  if (is.null(out)) data.frame() else out[!duplicated(out$id), , drop = FALSE]
}

# Is there anything to compare with? Same rule as in find_deals
has_history <- function(history, model, s)
  !is.na(model$ref_price) || nrow(comparables(history, model)) >= s$min_comps

comparables <- function(history, model) {
  comps <- history[!is.na(history$qty) & history$qty == 1 &
                   history$price >= model$floor & history$price <= model$ceiling, , drop = FALSE]
  comps[!duplicated(paste(normalise(comps$title), comps$price)), , drop = FALSE]
}

# Price logic: compare each ad with the median asking price of the same model.

find_deals <- function(ads, history, model, s) {
  comps <- comparables(history, model)
  out <- lapply(seq_len(nrow(ads)), function(i) {
    a <- ads[i, ]
    others <- comps$price[comps$id != a$id]
    if (is.na(a$price) || a$price <= 0) return(NULL)
    notes <- character()
    if (length(others) >= s$min_comps) med <- stats::median(others)
    else if (!is.na(model$ref_price)) { med <- model$ref_price; notes <- "Compared with your ref_price" }
    else return(NULL)
    qty <- a$qty
    if (is.na(qty)) { qty <- 1L; notes <- c(notes, "Several items, number not stated") }

    total <- a$price
    if (qty > 1) {
      if (a$price / qty < model$floor) {          # too low for the lot: price must be per piece
        total <- a$price * qty
        notes <- c(notes, paste("Price read as per piece, x", qty))
      } else if (a$price <= 1.5 * med) {
        notes <- c(notes, paste("Check that the price covers all", qty))
      }
    }
    unit <- total / qty
    if (unit < model$floor) return(NULL)          # placeholder price, or only a part
    cost   <- total + s$cost_per_find
    profit <- s$resale_factor * med * qty - cost
    if (profit < s$min_profit || profit / cost < s$min_margin) return(NULL)
    if (unit < 0.4 * med) notes <- c(notes, "Very cheap: check authenticity and condition")
    data.frame(id = a$id, model = model$model, title = a$title, price = a$price, qty = qty,
               unit_price = round(unit), median_price = round(med), comps = length(others),
               est_profit = round(profit), location = a$location, image = a$image,
               notes = paste(notes, collapse = "; "), url = item_url(a$id, a$title), stringsAsFactors = FALSE)
  })
  do.call(rbind, out)
}
