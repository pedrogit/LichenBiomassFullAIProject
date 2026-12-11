# Appended only to the temporary copy of each observed module.
b5Capture <- function(sim, key, fields) {
  directory <- getOption("b5.tracePath")
  path <- file.path(directory, paste(key, time(sim), "rds", sep = "."))
  if (file.exists(path)) stop("B5 duplicate observation: ", path)
  values <- lapply(fields, function(field) {
    x <- sim[[field]]
    if (!inherits(x, "SpatRaster") || terra::nlyr(x) != 1L)
      stop("B5 missing single-layer raster at ", key, ": ", field)
    list(grid = list(dim = dim(x), extent = as.vector(terra::ext(x)), crs = terra::crs(x)),
         cells = as.vector(terra::values(x)))
  })
  saveRDS(setNames(values, names(fields)), path)
}

b5Observe <- function(original, events) {
  force(original)
  force(events)
  function(sim, eventTime, eventType) {
    if (identical(eventType, "reComputeLichenBiomassMap")) {
      b5Capture(sim, "lichen-input", c(forest = "WB_HartJohnstoneForestClassesMap",
        nonforest = "WB_NonForestedVegClassesMap", groups = "pixelGroupMap"))
      stopifnot(is.data.frame(sim$cohortData), nrow(sim$cohortData) > 0L)
    }
    sim <- original(sim, eventTime, eventType)
    fields <- events[[eventType]]
    if (!is.null(fields)) b5Capture(sim, eventType, fields)
    invisible(sim)
  }
}
