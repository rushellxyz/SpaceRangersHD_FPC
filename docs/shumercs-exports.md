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

### Pascal callback (67)

`ProtAltAdd` `ProtAltCond` `ProtAltOn` `ProtAltOwn` `ProtArmyFree` `ProtArmyLand`
`ProtArmyPlan` `ProtArmyPlanAdj` `ProtArmyPlanDest` `ProtArmyPlanInfo`
`ProtArmyPlanNeed` `ProtArmyPlanPlanet` `ProtArmyPlanStar` `ProtArmyStray`
`ProtAwardMedal` `ProtBountyLine` `ProtCallBlock` `ProtClanPeace` `ProtDropBoxOn`
`ProtEconNews` `ProtExeOk` `ProtFire` `ProtFrontDist` `ProtGhostFix` `ProtGroupInfo`
`ProtHQCatch` `ProtHullInit` `ProtHullKind` `ProtKill` `ProtMapInit` `ProtMapVersion`
`ProtMercKill` `ProtNewsInit` `ProtNewsMute` `ProtNewsSet` `ProtNstMode` `ProtOffAdd`
`ProtOffCount` `ProtOffInit` `ProtOffNew` `ProtOffShips` `ProtOffStart` `ProtOpEminent`
`ProtOpInit` `ProtOpMode` `ProtOpParam` `ProtOpRanks` `ProtOpTitlePick` `ProtOwnBadge`
`ProtRelInit` `ProtRelSet` `ProtSaveEmblem` `ProtScoreMark` `ProtSelfFollow`
`ProtSeriesSet` `ProtStRelFix` `ProtStarHolders` `ProtTerrHasDll` `ProtTerrMode`
`ProtTerrName` `ProtTerrSet` `ProtTruceSweep` `ProtTypeClear` `ProtTypeInit`
`ProtTypeSet` `ProtWbAtk` `ProtX28`

### Deferred (35)

`ProtBigOwn` `ProtCamo` `ProtCivAway` `ProtCivClear` `ProtCivGuest` `ProtCivKick`
`ProtCivStray` `ProtClanLeave` `ProtDom` `ProtFleetAdopt` `ProtFleetInit`
`ProtFleetPick` `ProtFleetShopDaily` `ProtInvestOff` `ProtKellerMortal` `ProtMercPick`
`ProtProgOff` `ProtPwAdd` `ProtPwAddTo` `ProtPwBegin` `ProtPwChance` `ProtPwClear`
`ProtPwRatio` `ProtPwStar` `ProtPwUnits` `ProtQuestsFail` `ProtRCWinBlock` `ProtRenKit`
`ProtShipStrength` `ProtShotArm` `ProtShotInit` `ProtSpaceWin` `ProtStarStrength`
`ProtTerronLock` `ProtVideo`

### Unregistered (7)

`ProtCalcStrengthOk` `ProtFlagRehomed` `ProtKillTally` `ProtProf` `ProtPwInfo`
`ProtSlgScan` `ProtVideoFrame`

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

### Pascal callback (16)

`RenCanDock` `RenDropHas` `RenDropTake` `RenEmployer` `RenHQGuard` `RenKit`
`RenLoadReset` `RenPlanetFloor` `RenReloc` `RenSab` `RenSabOpen` `RenSpy` `RenSquad`
`RenStarDays` `RenTypeShow` `RenWatch`

### Unregistered (5)

`RenBail` `RenBuyDrop` `RenDllOn` `RenDocsWindow` `RenOp`

### Unregistered diagnostic (17)

`RenBdTest` `RenCargoTest` `RenDllTest` `RenEmbTest` `RenEmployerTest` `RenHQTest`
`RenHopeTest` `RenHqlTest` `RenLibTest` `RenMusTest` `RenPwTest` `RenRelocTest`
`RenSabTest` `RenSpyTest` `RenSquadTest` `RenTypeTest` `RenWatchTest`
