# Native mod coverage

These are the named PE exports in the builds identified in [DEVELOPING.md](../DEVELOPING.md). The list counts aliases separately. A callback means that there is Pascal code for at least one operation. It does not guarantee parity for every mode or side effect. Deferred signatures support binding and save rebinding. Calling one raises an exception. Unregistered names also fail explicitly. Diagnostic names are classified by spelling only.

## ShuMercsHQ_Ranks.dll

### Pascal callback (20)

`ProtFactionChained` `ProtFactionInit` `ProtFactionRefresh` `ProtFactionVersion`
`ProtFactionWar` `ProtGuestSet` `ProtKCSet` `ProtPlayerEmblem` `ProtRanksClear`
`ProtRanksCount` `ProtRanksImages` `ProtRanksInit` `ProtRanksRemove` `ProtRanksSet`
`ProtRanksVersion` `ProtStarCount` `ProtStarPresence` `ProtWarBar` `ProtWarBarInit`
`ProtWarBarShow`

### Decorated alias (11)

`_ProtFactionChained@0` `_ProtFactionInit@0` `_ProtFactionRefresh@0`
`_ProtFactionVersion@0` `_ProtFactionWar@0` `_ProtRanksClear@0` `_ProtRanksCount@0`
`_ProtRanksImages@0` `_ProtRanksInit@0` `_ProtRanksVersion@0` `_ProtWarBarInit@0`

## ShuMercsHQ_Prot.dll

### Pascal callback (22)

`ProtAltAdd` `ProtAltCond` `ProtAltOn` `ProtAltOwn` `ProtBountyLine` `ProtCallBlock`
`ProtClanPeace` `ProtEconNews` `ProtExeOk` `ProtHQCatch` `ProtKill` `ProtMapVersion`
`ProtMercKill` `ProtRelInit` `ProtRelSet` `ProtScoreMark` `ProtSelfFollow`
`ProtSeriesSet` `ProtTerrHasDll` `ProtTerrMode` `ProtTerrSet` `ProtX28`

### Deferred (77)

`ProtArmyFree` `ProtArmyLand` `ProtArmyPlan` `ProtArmyPlanAdj` `ProtArmyPlanDest`
`ProtArmyPlanNeed` `ProtArmyPlanPlanet` `ProtArmyPlanStar` `ProtArmyStray`
`ProtAwardMedal` `ProtBigOwn` `ProtCamo` `ProtCivAway` `ProtCivClear` `ProtCivGuest`
`ProtCivKick` `ProtCivStray` `ProtClanLeave` `ProtDom` `ProtDropBoxOn` `ProtFire`
`ProtFleetAdopt` `ProtFleetInit` `ProtFleetPick` `ProtFleetShopDaily` `ProtFrontDist`
`ProtGhostFix` `ProtGroupInfo` `ProtHullInit` `ProtHullKind` `ProtInvestOff`
`ProtKellerMortal` `ProtMapInit` `ProtMercPick` `ProtNewsInit` `ProtNewsMute`
`ProtNstMode` `ProtOffAdd` `ProtOffInit` `ProtOffNew` `ProtOffShips` `ProtOffStart`
`ProtOpEminent` `ProtOpInit` `ProtOpMode` `ProtOpParam` `ProtOpRanks` `ProtOpTitlePick`
`ProtOwnBadge` `ProtProgOff` `ProtPwAdd` `ProtPwAddTo` `ProtPwBegin` `ProtPwChance`
`ProtPwClear` `ProtPwRatio` `ProtPwStar` `ProtPwUnits` `ProtQuestsFail` `ProtRCWinBlock`
`ProtRenKit` `ProtSaveEmblem` `ProtShipStrength` `ProtShotArm` `ProtShotInit`
`ProtSpaceWin` `ProtStRelFix` `ProtStarHolders` `ProtStarStrength` `ProtTerrName`
`ProtTerronLock` `ProtTruceSweep` `ProtTypeClear` `ProtTypeInit` `ProtTypeSet`
`ProtVideo` `ProtWbAtk`

### Unregistered (10)

`ProtArmyPlanInfo` `ProtCalcStrengthOk` `ProtFlagRehomed` `ProtKillTally` `ProtNewsSet`
`ProtOffCount` `ProtProf` `ProtPwInfo` `ProtSlgScan` `ProtVideoFrame`

### Unregistered diagnostic (75)

`ProtAltTest` `ProtB30Test` `ProtBciTest` `ProtBcrTest` `ProtBgTest` `ProtBigTest`
`ProtBmTest` `ProtBountyLineTest` `ProtBtlTest` `ProtCallTest` `ProtCamoTest`
`ProtCdpTest` `ProtCivTest` `ProtClanPeaceTest` `ProtClanTest` `ProtCpcTest`
`ProtDomTest` `ProtDropBoxTest` `ProtEconTest` `ProtFireTest` `ProtFlagTest`
`ProtFleetTest` `ProtFleetTickTest` `ProtGuardTest` `ProtHQCatchTest` `ProtHQRTest`
`ProtHullTest` `ProtIllTest` `ProtInjTest` `ProtInvestTest` `ProtIsrTest`
`ProtKellerMortalTest` `ProtKellerPinTest` `ProtKmdTest` `ProtMapTestCell`
`ProtMapTestDepth` `ProtMapTestHook` `ProtMercKillTest` `ProtMslTest` `ProtNewsTest`
`ProtNstTest` `ProtOffTestCp` `ProtOffTestSet` `ProtOffTestThunk` `ProtOpTest`
`ProtOwnBadgeTest` `ProtPbeTest` `ProtPcwTest` `ProtPlanetPanelTest` `ProtPlanetRelTest`
`ProtProgTest` `ProtPwTestSet` `ProtRaTest` `ProtRaidTest` `ProtRelTest`
`ProtRelTestHook` `ProtRhgTest` `ProtRreTest` `ProtScanTest` `ProtScoreTest`
`ProtSelfFollowTest` `ProtSeriesTest` `ProtShotTestSet` `ProtSlgTest` `ProtSliTest`
`ProtSpaceWinTest` `ProtStRelTest` `ProtStarFightTest` `ProtStarOwnerTest`
`ProtTerronLockTest` `ProtTrtTest` `ProtTruceNdTest` `ProtUnloadTest` `ProtWraTest`
`ProtX28Test`

## ShuMercs_Renovation.dll

### Pascal callback (11)

`RenCanDock` `RenDropHas` `RenDropTake` `RenEmployer` `RenHQGuard` `RenKit`
`RenLoadReset` `RenPlanetFloor` `RenSquad` `RenStarDays` `RenTypeShow`

### Unregistered (10)

`RenBail` `RenBuyDrop` `RenDllOn` `RenDocsWindow` `RenOp` `RenReloc` `RenSab`
`RenSabOpen` `RenSpy` `RenWatch`

### Unregistered diagnostic (17)

`RenBdTest` `RenCargoTest` `RenDllTest` `RenEmbTest` `RenEmployerTest` `RenHQTest`
`RenHopeTest` `RenHqlTest` `RenLibTest` `RenMusTest` `RenPwTest` `RenRelocTest`
`RenSabTest` `RenSpyTest` `RenSquadTest` `RenTypeTest` `RenWatchTest`
