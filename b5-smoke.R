# Opt-in integration test. Source this file, then call runB5Smoke().
runB5Smoke <- function(projectRoot, runDir) {
  projectRoot <- normalizePath(projectRoot, winslash = "/", mustWork = TRUE)
  if (file.exists(runDir)) stop("Use a new B5 run directory: ", runDir)
  dir.create(runDir, recursive = TRUE)
  runDir <- normalizePath(runDir, winslash = "/", mustWork = TRUE)
  paths <- as.list(setNames(file.path(runDir, c("modules", "inputs", "outputs", "cache", "scratch")),
    c("modulePath", "inputPath", "outputPath", "cachePath", "scratchPath")))
  invisible(lapply(paths, dir.create))
  paths$terraPath <- file.path(paths$scratchPath, "terra")
  paths$rasterPath <- file.path(paths$scratchPath, "raster")
  dir.create(paths$terraPath)
  dir.create(paths$rasterPath)
  tracePath <- file.path(runDir, "trace")
  dir.create(tracePath)

  oldLibs <- .libPaths()
  on.exit(.libPaths(oldLibs), add = TRUE)
  .libPaths(c(file.path(projectRoot, "packages", "4.5"), oldLibs))
  oldOptions <- options(spades.useRequire = FALSE, Require.install = FALSE,
    Require.offlineMode = TRUE, reproducible.useCloud = FALSE,
    reproducible.interactiveOnDownloadFail = FALSE, LandR.scanfiMirror = FALSE,
    reproducible.urlRemap = NULL, b5.tracePath = tracePath,
    reproducible.cachePath = paths$cachePath, spades.inputPath = paths$inputPath,
    spades.outputPath = paths$outputPath, spades.modulePath = paths$modulePath,
    spades.scratchPath = paths$scratchPath, rasterTmpDir = paths$rasterPath)
  on.exit(options(oldOptions), add = TRUE)
  withr::local_seed(1234L, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion",
    .rng_sample_kind = "Rejection")
  oldTemp <- terra::terraOptions(print = FALSE)$tempdir
  terra::terraOptions(tempdir = paths$terraPath)
  on.exit(terra::terraOptions(tempdir = oldTemp), add = TRUE)

  modules <- c("Biomass_borealDataPrep", "Biomass_core",
    "WB_NonForestedVegClasses", "WB_HartJohnstoneForestClasses", "WB_VegBasedDrainage",
    "WB_LichenBiomass")
  original <- file.path(projectRoot, "modules", modules)
  runId <- "area_05_coupled_provincial_20261203-172828-6288"
  historical <- file.path(projectRoot, "outputs", runId, "area_05")
  predictorDir <- file.path(projectRoot, "cache", runId, "area_05")
  inputDir <- file.path(projectRoot, "inputs")
  raw <- c("CHECKSUMS.txt", "speciesTraits.csv", "biomass-succession_test.txt")
  ageFile <- file.path(inputDir, "SCANFI_age_median_2020_v2_20260119.tif")
  structureFiles <- file.path(inputDir, paste0("SCANFI_att_", c("height", "closure"), "_2020_v2_20260119.tif"))
  districtFiles <- file.path(inputDir, "Ecodistricts", paste0("ecodistricts.", c("shp", "shx", "dbf", "prj")))
  fireFiles <- unlist(lapply(c("1972to2020_20250630", "2021to2024_20250630"), function(tag)
    file.path(inputDir, paste0("NFDB_poly_", tag, ".", c("shp", "shx", "dbf", "prj")))))
  terrain <- c(TWIMap = "TWI", AspectMap = "aspect", DownslopeDistMap = "downslopeDist")
  soil <- c(Clay = "clay", Sand = "sand", Silt = "silt", BD = "bdod")
  primary <- paste0("CANSIS_", names(soil), "_X0_5_cm_100m1980-2000v1_postProcessed.tif")
  patch <- paste0("SoilGrids_", soil, "_0-5cm_mean_postProcessed_float32.tif")
  terrainFiles <- paste0("plotAndPixelGroupAreaDem_", terrain, ".tif")
  ecoFiles <- paste0("NA_CEC_Eco_Level3_postProcessed.", c("shp", "shx", "dbf", "prj"))
  observer <- file.path(projectRoot, "LichenBiomassFullAIProject", "b5-observers.R")
  modelFile <- file.path(historical, "drainage_model.rds")
  speciesFile <- file.path(historical, "speciesLayers_2020_e340914db00d53c4.tif")
  referenceMap <- file.path(historical, "WB_HartJohnstoneForestClasses_100.tif")
  lccFile <- file.path(inputDir, "rstLCC_e340914db00d53c4_2020.tif")
  biomassFile <- file.path(inputDir, "biomass_e340914db00d53c4_2020_SCANFI.tif")
  wetlandFile <- file.path(inputDir, "canadian-wetland-inventory-v3a-classification.tif")
  required <- c(file.path(original, paste0(modules, ".R")), observer, modelFile, referenceMap,
    lccFile, biomassFile, wetlandFile, speciesFile, districtFiles, fireFiles, ageFile, structureFiles,
    file.path(inputDir, raw), file.path(predictorDir, c(terrainFiles, primary, patch, ecoFiles)))
  missing <- required[!file.exists(required)]
  if (length(missing)) stop("B5 missing local prerequisites:\n", paste(missing, collapse = "\n"))
  moduleFiles <- unlist(lapply(original, function(dir) c(file.path(dir, paste0(basename(dir), ".R")),
    list.files(file.path(dir, "R"), pattern = "\\.[Rr]$", full.names = TRUE, recursive = TRUE))))
  saveRDS(list(seed = 1234L, years = c(0, 10, 20), moduleFiles = tools::md5sum(moduleFiles),
    R = R.version.string, LandR = packageVersion("LandR"), SpaDES.core = packageVersion("SpaDES.core"),
    model = tools::md5sum(modelFile), sourceFiles = file.info(required)[, c("size", "mtime")]),
    file.path(runDir, "provenance.rds"))

  template <- terra::rast(referenceMap)
  # A 25 km square in Area 5; the archived classification includes spruce here.
  centre <- c(-642932, 7700265)
  box <- terra::ext(centre[1] + c(-12500, 12500), centre[2] + c(-12500, 12500))
  studyArea <- terra::as.polygons(box, crs = terra::crs(template))
  buffered <- terra::buffer(studyArea, 30000)
  template <- terra::crop(template, box)
  terra::writeVector(studyArea, file.path(runDir, "study-area.gpkg"))
  # The modules can update their local registrations, never the originals.
  message("B5 staging local biomass inputs in ", paths$inputPath)
  if (!all(file.copy(file.path(inputDir, raw), paths$inputPath))) stop("B5 input staging failed.")

  watch <- list(
    WB_NonForestedVegClasses = list(reComputeNonForestedAreaMap = c(nonforest = "WB_NonForestedVegClassesMap")),
    WB_HartJohnstoneForestClasses = list(
      reComputeHJForestClassesMap = c(forest = "WB_HartJohnstoneForestClassesMap"),
      refineHJForestClassesMap = c(forest = "WB_HartJohnstoneForestClassesMap")),
    WB_VegBasedDrainage = list(reComputeDrainageMap = c(drainage = "WB_VegBasedDrainageMap")),
    WB_LichenBiomass = list(reComputeLichenBiomassMap = c(lichen = "WB_LichenBiomassMap")))
  for (i in seq_along(modules)) {
    target <- file.path(paths$modulePath, modules[i])
    dir.create(target)
    entries <- file.path(original[i], c(paste0(modules[i], ".R"), "R", "data", "submodules"))
    if (!all(file.copy(entries[file.exists(entries)], target, recursive = TRUE)))
      stop("B5 could not stage ", modules[i])
    events <- watch[[modules[i]]]
    if (!is.null(events)) {
      handler <- paste0("doEvent.", modules[i])
      cat("\n", readLines(observer), "\n", paste0(handler, " <- b5Observe(", handler, ", ",
        paste(deparse(events), collapse = "\n"), ")"), "\n",
        file = file.path(target, paste0(modules[i], ".R")), sep = "\n", append = TRUE)
    }
  }
  # Supply the same local CWIM source used for the ten-area run through the
  # public input interface, without changing the LandR namespace.
  wetTemplate <- terra::mask(terra::init(terra::extend(template, terra::ext(buffered), snap = "out"), 1), buffered)
  wetland <- LandR::prepInputs_CWIM(to = wetTemplate, url = wetlandFile)
  align <- function(file, method) terra::mask(terra::project(terra::rast(file), wetTemplate, method = method), wetTemplate)
  clipVector <- function(file) {
    x <- terra::vect(file, proxy = TRUE)
    localArea <- terra::project(buffered, terra::crs(x))
    x <- terra::vect(file, extent = terra::ext(localArea))
    x <- terra::crop(x, localArea)
    terra::project(x, terra::crs(wetTemplate))
  }
  fire <- lapply(fireFiles[grepl("\\.shp$", fireFiles)], function(file) {
    x <- clipVector(file)
    x[x$YEAR >= 1950 & x$YEAR <= 2020, "YEAR"]
  })
  fire <- Filter(function(x) nrow(x) > 0L, fire)
  fire <- if (length(fire)) terra::rasterize(do.call(rbind, fire), wetTemplate, field = "YEAR", fun = "max") else
    terra::init(wetTemplate, NA_real_)
  age <- LandR::replaceAgeInFires(terra::as.int(align(ageFile, "bilinear") + 0.5), fire, startTime = 2020)
  species <- align(speciesFile, "near")
  lcc <- terra::crop(terra::rast(lccFile), template)
  # LandR's prepared SCANFI uses the NTEMS codes except rock (30) and disturbed (240).
  lcc <- terra::classify(lcc, rbind(c(30, 32), c(240, 50)))
  polygons <- terra::project(terra::vect(file.path(predictorDir, ecoFiles[1])), terra::crs(template))
  model <- readRDS(modelFile)
  polygons$ecoprov <- factor(polygons$NA_L3NAME, levels = model$xlevels$ecoprov)
  eco <- terra::rasterize(polygons, template, field = "ecoprov")
  names(eco) <- "ecoprov"
  rasters <- setNames(lapply(file.path(predictorDir, terrainFiles), terra::rast), names(terrain))
  for (i in seq_along(soil)) {
    rasters[[paste0("WB_VBD_", names(soil)[i], "Map")]] <- terra::cover(
      terra::crop(terra::rast(file.path(predictorDir, primary[i])), template),
      terra::crop(terra::rast(file.path(predictorDir, patch[i])), template) / if (soil[i] == "bdod") 100 else 10)
  }
  objects <- c(list(studyArea = studyArea, studyAreaLarge = buffered, studyArea_biomassParam = buffered,
    rasterToMatch = terra::mask(terra::init(template, 1), studyArea), rasterToMatch_biomassParam = wetTemplate,
    speciesLayers = species, sppNameVector = names(species), rstWetland = wetland,
    rstLCC = align(lccFile, "near"), rawBiomassMap = align(biomassFile, "bilinear"),
    rstCanopyHeight = align(structureFiles[1], "bilinear"), rstCanopyClosure = align(structureFiles[2], "bilinear"),
    standAgeMap = age, firePerimeters = fire, ecoregionLayer = sf::st_as_sf(clipVector(districtFiles[1])),
    WB_NonForestedVegClassesBaseLCCMap = lcc,
    WB_VegBasedDrainageModel = model, EcoProvincesMap = eco), rasters)
  params <- list(.globals = list(sppEquivCol = "LandR"),
    Biomass_borealDataPrep = list(.useCloud = FALSE, useCloudCacheForStats = FALSE, .plots = "none"),
    Biomass_core = list(successionTimestep = 10, .plots = "none"),
    WB_HartJohnstoneForestClasses = list(useDrainage = TRUE, plotAndSaveFinalSummary = FALSE, .plots = "none"))
  sim <- SpaDES.core::simInit(modules = modules, objects = objects, paths = paths, params = params,
    times = list(start = 0, end = 20, timeunit = "year"))
  sim <- SpaDES.core::spades(sim)
  events <- as.data.frame(SpaDES.core::completed(sim))[, c("eventTime", "moduleName", "eventType", "eventPriority")]
  utils::write.csv(events, file.path(runDir, "events.csv"), row.names = FALSE)
  result <- checkB5Smoke(events, tracePath)
  saveRDS(result, file.path(runDir, "passed.rds"))
  invisible(result)
}

checkB5Smoke <- function(events, tracePath) {
  years <- c(0, 10, 20)
  downstream <- c("WB_NonForestedVegClasses:reComputeNonForestedAreaMap",
    "WB_HartJohnstoneForestClasses:reComputeHJForestClassesMap", "WB_VegBasedDrainage:reComputeDrainageMap",
    "WB_HartJohnstoneForestClasses:refineHJForestClassesMap", "WB_LichenBiomass:reComputeLichenBiomassMap")
  key <- paste(events$moduleName, events$eventType, sep = ":")
  if (!identical(as.numeric(events$eventTime[key %in% downstream]), rep(years, each = 5L)))
    stop("B5 unexpected downstream event times or counts.")
  result <- lapply(years, function(year) {
    core <- if (year == 0) c("init", "mortalityAndGrowth", "summaryBGM") else
      c("Dispersal", "mortalityAndGrowth", "cohortAgeReclassification", "summaryRegen", "summaryBGM")
    expected <- c(paste0("Biomass_core:", core), downstream)
    if (!identical(key[events$eventTime == year & key %in% expected], expected))
      stop("B5 unexpected completed event order at year ", year)
    read <- function(event) readRDS(file.path(tracePath, paste(event, year, "rds", sep = ".")))
    before <- read("reComputeHJForestClassesMap")$forest
    refined <- read("refineHJForestClassesMap")$forest
    drainage <- read("reComputeDrainageMap")$drainage
    nonforest <- read("reComputeNonForestedAreaMap")$nonforest
    lichenInput <- read("lichen-input")
    lichen <- read("reComputeLichenBiomassMap")$lichen
    if (!identical(refined, lichenInput$forest) || !identical(nonforest, lichenInput$nonforest))
      stop("B5 lichen did not receive the current vegetation maps at year ", year)
    grids <- lapply(list(before, drainage, nonforest, lichen, lichenInput$groups), `[[`, "grid")
    if (!all(vapply(grids, identical, logical(1), refined$grid)))
      stop("B5 raster grid mismatch at year ", year)
    if (!any(!is.na(drainage$cells)) || any(!is.na(drainage$cells) & !drainage$cells %in% 1:2))
      stop("B5 invalid drainage output at year ", year)
    spruce <- which(before$cells == 6 & drainage$cells == 1)
    expectedForest <- before$cells
    expectedForest[spruce] <- 7
    if (!length(spruce) || !identical(expectedForest, refined$cells))
      stop("B5 spruce refinement rule was not exercised or failed at year ", year)
    eligible <- refined$cells %in% c(3, 4, 6, 7)
    if (!any(!is.na(nonforest$cells) & is.na(refined$cells)) ||
        !any(is.finite(lichen$cells[eligible])) ||
        any(!is.na(lichen$cells) & (!is.finite(lichen$cells) | lichen$cells < 0)))
      stop("B5 missing nonforest coverage or invalid lichen output at year ", year)
    list(year = year, refinedSpruce = length(spruce), forest = refined$cells,
      drainage = drainage$cells, nonforest = nonforest$cells, lichen = lichen$cells)
  })
  list(events = events, maps = result)
}
