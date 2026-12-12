program NativeScriptImports;

uses
  cthreads,
  Classes,
  SysUtils,
  EC_BlockPar,
  EC_Buf,
  aGroup,
  aPath,
  aConst,
  aRanger,
  aRuins,
  ProtectorateCampaign,
  ProtectorateOffensive,
  EC_Data,
  EC_Expression,
  GameObjectRegistry,
  GameScriptLibrary,
  Globals,
  GR_Main,
  aGalaxy,
  aGalaxyStruct,
  aItem,
  aMyFunction,
  aPacket,
  aPlanet,
  aPlayer,
  aScript,
  aShip,
  ProtectorateNative,
  ShuMercsNative;

const
  CampaignPath = 'Mods\ShusRangers\RiseOfTheProtectorate\DATA\Script\ShuMercsHQ_Prot.dll';
  RanksPath = 'Mods\ShusRangers\RiseOfTheProtectorate\DATA\Script\ShuMercsHQ_Ranks.dll';
  RenovationPath = 'Mods\ShusRangers\ShuMercs\DATA\Script\ShuMercs_Renovation.dll';
  Imports: array[0..129] of WideString = (
    'ClearRank', 'CountRanks', 'SetRank', 'RemoveRank', 'RankVersion', 'FactionVersion', 'StarDays', 'DropHas', 'DropTake',
    'InitRanks', 'RankImages', 'LoadReset', 'TypeShow', 'PlanetFloor', 'WarInit', 'WarShow', 'WarBar', 'SetEmblem',
    'RenHQGuard', 'RenCanDock', 'ProtAltAdd', 'ProtAltCond', 'ProtAltOn', 'ProtAltOwn',
    'ProtSeriesSet', 'ProtEconNews', 'ProtCallBlock', 'ProtScoreMark', 'ProtSelfFollow', 'ProtTerrSet',
    'ProtTerrMode', 'ProtTerrHasDll', 'ProtBountyLine', 'ProtMercKill', 'ProtRelInit', 'ProtRelSet',
    'ProtStarPresence', 'ProtStarCount', 'ProtFactionInit', 'ProtFactionRefresh', 'ProtFactionWar', 'ProtGuestSet', 'ProtKCSet',
    'ProtOffInit', 'ProtOffNew', 'ProtOffAdd', 'ProtOffStart', 'ProtOffShips', 'ProtOffCount',
    'ProtNewsInit', 'ProtNewsMute', 'ProtOpInit', 'ProtOpMode', 'ProtOpParam', 'ProtOpEminent', 'ProtOpTitlePick', 'ProtSaveEmblem',
    'ProtOwnBadge', 'ProtDropBoxOn', 'ProtGhostFix',
    'ProtMapInit', 'ProtTerrName', 'ProtTypeInit', 'ProtTypeSet', 'ProtTypeClear',
    'ProtStRelFix', 'ProtStarHolders', 'ProtNstMode', 'ProtWbAtk',
    'RenSab', 'RenSabOpen', 'RenWatch', 'RenReloc', 'RenSpy',
    'ProtArmyPlanStar', 'ProtArmyPlanPlanet', 'ProtArmyPlanInfo', 'ProtArmyPlanNeed', 'ProtArmyPlanDest', 'ProtArmyPlanAdj',
    'ProtArmyFree', 'ProtArmyLand', 'ProtArmyStray', 'ProtFire', 'ProtTruceSweep',
    'ProtGroupInfo', 'ProtHullInit', 'ProtHullKind',
    'ProtFrontDist', 'ProtQuestsFail',
    'ProtClanLeave', 'ProtInvestOff', 'ProtProgOff', 'ProtRCWinBlock', 'ProtPwChance',
    'ProtCivAway', 'ProtCivClear', 'ProtCivGuest', 'ProtCivStray', 'ProtCivKick',
    'RenBuyDrop',
    'ProtShipStrength', 'ProtStarStrength',
    'ProtSpaceWin',
    'ProtDom',
    'ProtPwBegin', 'ProtPwAdd', 'ProtPwStar', 'ProtPwClear', 'ProtPwAddTo', 'ProtPwUnits', 'ProtPwRatio', 'ProtFleetShopDaily',
    'ProtPwInfo',
    'ProtFleetInit', 'ProtFleetAdopt', 'ProtFleetPick', 'ProtVideo',
    'ProtMercPick',
    'ProtBigOwn', 'ProtFlagRehomed', 'ProtTerronLock', 'ProtKellerMortal',
    'RenKit', 'RenSquad', 'RenEmployer', 'ProtKill', 'ProtMapVersion', 'ProtExeOk', 'ProtArmyPlan'
  );

var
  ImportVariable: WideString;
  Scope: TVarArrayEC;
  Definitions, Definition: TBlockParEC;
  AssetDefinitions, Bitmaps, ShipIcons, RatingIcons: TBlockParEC;
  Star: TStar;
  Ship: TShip;
  Bounty: TCustomShipInfo;
  Player: TPlayer;
  Planet: TPlanet;
  OriginalEncodedPlayer: PtrUInt;
  Item, OtherItem: TItem;
  I: Integer;

procedure Check(Condition: Boolean; const Message: string);
begin
  if not Condition then
    raise Exception.Create(Message);
end;

procedure ExpectValue(const Expression: WideString; Expected: Integer);
begin
  ExecuteScriptText('Value = ' + Expression + ';', Scope);
  Check(Scope.GetVarNE('Value').GetInt = Expected, UTF8Encode(Expression));
end;

procedure ExpectImportError(const Script, Fragment: WideString);
begin
  try
    ExecuteScriptText(Script, Scope);
  except
    on E: EScriptImportError do
    begin
      Check(E.Report <> nil, E.Message);
      Check(Pos(Fragment, E.Report.OriginalMessage) > 0, E.Message);
      Exit;
    end;
  end;
  raise Exception.Create('Expected EScriptImportError for ' + UTF8Encode(Script));
end;

procedure TestOffensive;
var
  Target: TStar;
  Group: TGroup;
  Buffer: TBufEC;
begin
  Galaxy.LiberationGroups := TList.Create;
  Target := TStar.Create;
  Buffer := TBufEC.Create;
  Galaxy.Stars.Add(Target);
  try
    Target.Id := 2;
    Star.Id := 1;
    Ship.Id := 12;
    Ship.TypeId := stWarrior;
    Ship.CurrentStar := Star;
    Galaxy.CurrentTurn := 500;
    Star.Planets.Add(Planet);
    Star.Ships.Add(Ship);
    Scope.Add('Target', vkDword).SetDword(PtrUInt(Target));
    Scope.Add('Handle', vkInt);
    Scope.Add('RegisteredHome', vkDword);
    ExpectValue('ProtDom(1,Ship,Target)', -1);
    Ship.TypeId := rstDominion;
    ExpectValue('ProtDom(1,Ship,Target)', 0);
    Star.Dominion := Ship;
    ExpectValue('ProtDom(0,Star,0)', 1);
    ExpectValue('ProtDom(1,Ship,Star)', 1);
    ExpectValue('ProtDom(1,Ship,Target)', 2);
    ExpectValue('ProtTerrSet("1")', 1);
    Target.Dominion := Player;
    ExpectValue('ProtDom(1,Ship,Target)', 3);
    Target.Dominion := nil;
    ExpectValue('ProtDom(1,Ship,Target)', 4);
    ExpectValue('ProtDom(0,Star,0)', 0);
    ExecuteScriptText('RegisteredHome = ProtDom(2,Ship,0);', Scope);
    Check(Scope.GetVarNE('RegisteredHome').GetDword = PtrUInt(Target), 'Full-width Dominion home returned through int');
    Check(Ship.CurrentStar = Star, 'Station teleport remains a separate script action');
    Target.Dominion := nil;
    Ship.TypeId := stWarrior;
    ExpectValue('ProtTerrSet("")', 0);
    ExpectValue('ProtOffInit() & 7', 7);
    ExpectValue('ProtOffNew(Star,Star)', 0);
    ExecuteScriptText('Handle = ProtOffNew(Target,Star);', Scope);
    ExpectValue('ProtOffCount()', 1);
    ExpectValue('ProtGroupInfo(0,0)', 0);
    Check(CoalitionGroupCount = 0, 'Offensive does not consume a Coalition group slot');
    ExpectValue('ProtOffAdd(Handle,Ship)', 1);
    ExpectValue('ProtOffAdd(Handle,Ship)', 0);
    ExpectValue('ProtOffStart(Handle,7)', 1);
    ExpectValue('ProtOffStart(Handle,7)', 0);
    ExpectValue('ProtOffShips(2)', 1);
    Group := TGroup(Ship.LiberationGroup);
    Check((Group.Route[2].WaitUntilTurn = 507) and (Group.Route[3].Target = Target), 'Offensive route');
    Group.GenerationSeed := 123;
    Group.Route[2].WaitMode := GroupWaitUntilTurn;
    ExpectValue('ProtGroupInfo(0,0)', 1);
    ExpectValue('ProtGroupInfo(0,1)', 2);
    ExpectValue('ProtGroupInfo(0,2)', 1);
    ExpectValue('ProtGroupInfo(0,3)', 507);
    ExpectValue('ProtGroupInfo(0,4)', 1);
    Group.GenerationSeed := $50524F54;
    Group.Route[2].WaitMode := GroupWaitAssembly;
    Group.Save(Buffer);
    Group.Disband;
    Check(Ship.LiberationGroup = nil, 'Disband clears membership');
    Buffer.SetPosition(0);
    Group := TGroup.Create;
    Galaxy.LiberationGroups.Add(Group);
    Group.Load(Buffer, Galaxy);
    Group.ResolveLoadedReferences(Galaxy);
    Check((Group.Route[2].WaitUntilTurn = 507) and (Group.Route[3].Target = Target), 'Reloaded offensive route');
    Check(Ship.LiberationGroup = Group, 'Reloaded membership');
    ExpectValue('ProtOffShips(2)', 1);
    ExpectValue('ProtOffShips(-2)', 1);
    ExpectValue('ProtOffShips(2)', -1);
    ExecuteScriptText('Handle = ProtOffNew(Target,Star);', Scope);
    ExpectValue('ProtOffAdd(Handle,Ship)', 1);
    ExpectValue('ProtOffStart(Handle,-1)', 1);
    Group := TGroup(Ship.LiberationGroup);
    Check((Group.Route[0].Target = Target) and (Group.Route[2].Kind = soJump), 'Direct attack');
    Target.ControlFaction := sfCoalition;
    ExpectValue('ProtTruceSweep(1)', 0);
    ExpectValue('ProtTruceSweep(0)', 1000);
    Check(Ship.LiberationGroup = nil, 'Truce releases attacking ships');
  finally
    Buffer.Free;
    Star.Ships.Clear;
    Star.Planets.Clear;
    Galaxy.Stars.Remove(Target);
    Target.Free;
    Galaxy.LiberationGroups.Free;
  end;
end;

procedure TestSideSwitch;
var
  Dialog: PScriptDialogOverride;
  OldOverrides: TObjectList;
begin
  Player.PirateClanReal := True;
  ExpectValue('ProtClanLeave()', 1);
  ExpectValue('ProtClanLeave()', 0);
  Check(not Player.PirateClanReal, 'Real clan membership cleared');
  Player.ProgramRewardStocks[prgKellerCall] := 3;
  Player.ProgramRewardStocks[prgShock] := -1;
  Player.ProgramRewardStocks[prgDisconnection] := 2;
  Player.DestroyedDominatorHullMass := 30;
  ExpectValue('ProtProgOff()', 5);
  ExpectValue('ProtProgOff()', 0);
  Check((Player.LastDominatorProgramRewardTurn = Galaxy.CurrentTurn) and (Player.DestroyedDominatorHullMass = 0)
      and (Player.ProgramRewardStocks[prgShock] = 0), 'Reward counters cleared');
  Player.StationServiceLastUseTurns[cpCreateRangerCenter] := Galaxy.CurrentTurn + 1;
  ExpectValue('ProtInvestOff(1407)', 8);
  ExpectValue('ProtInvestOff(1407)', 0);
  Check((Player.StationServiceLastUseTurns[cpCreateRangerCenter] = Galaxy.CurrentTurn + 1)
      and (Player.StationServiceLastUseTurns[cpWarSubsidy] = Galaxy.CurrentTurn)
      and (Player.StationServiceLastUseTurns[cpPiratesSubsidy] = 0), 'Coalition project mask and future timestamps');
  ExpectValue('ProtQuestsFail()', 0);
  OldOverrides := ScriptDialogOverrides;
  ScriptDialogOverrides := TObjectList.Create;
  try
    New(Dialog);
    Dialog.DialogName := 'DialogRCWinIntro';
    ScriptDialogOverrides.Add(Dialog);
    ExpectValue('ProtRCWinBlock(1)', 3);
    Check((ScriptDialogOverrides.Count = 0) and BlockRCWin('DialogRCWinNew') and not BlockRCWin('OtherDialogRCWin'),
        'Queued and future RC win dialogs');
    ExpectValue('ProtRCWinBlock(0)', 1);
    Check(not BlockRCWin('DialogRCWin'), 'Campaign dialog override released');
  finally
    ScriptDialogOverrides.Free;
    ScriptDialogOverrides := OldOverrides;
  end;
end;

procedure TestCampaign;
var
  Ranger: TRanger;
  Binding: TScriptShip;
begin
  Galaxy.Rangers := TList.Create;
  Ranger := TRanger(TRanger.NewInstance);
  Binding := TScriptShip(TScriptShip.NewInstance);
  try
    Galaxy.Rangers.Add(Ranger);
    Ranger.Id := 991;
    Ranger.TypeId := stRanger;
    Ranger.TypeNameOverrideKey := 'ProtOperative';
    Ranger.ScriptShip := Binding;
    Binding.Data[3] := 3005;
    Scope.Add('Agent', vkDword).SetDword(PtrUInt(Ranger));
    ExpectValue('ProtNewsInit()', 3);
    ExpectValue('ProtNewsMute(1)', 3);
    Check(CoalitionNewsMuted and not CoalitionAwardsBlocked(Player), 'News toggle only');
    ExpectValue('ProtNewsMute(2)', 3);
    Check(not CoalitionNewsMuted and CoalitionAwardsBlocked(Player) and CoalitionAwardsBlocked(Ranger), 'Award toggle only');
    Check(not CoalitionAwardsBlocked(Ship), 'Ordinary ships keep their rewards');
    ExpectValue('ProtOpInit()', 3);
    Galaxy.EminentCareerShips[rcWarrior] := Player;
    ExpectValue('ProtOpMode(1)', 3);
    Check(OperativeTitles and (Galaxy.EminentCareerShips[rcWarrior] = nil), 'Operative era');
    ExpectValue('ProtOpParam(-1,0)', 0);
    ExpectValue('ProtOpParam(-1,0)', 1);
    ExpectValue('ProtOpParam(-2,0)', 0);
    ExpectValue('ProtOpParam(22,4)', 0);
    ExpectValue('ProtOpTitlePick(1,4,0) == 0', 1);
    ExpectValue('ProtOpTitlePick(0,5,0) == Agent', 1);
    ExpectValue('ProtOpEminent(0,Agent)', 1);
    Check(Galaxy.EminentCareerShips[rcTrader] = Ranger, 'New title attached to the correct ship');
    ExpectValue('ProtOpTitlePick(0,5,0) == 0', 1);
    ExpectValue('ProtOpEminent(0,Ship)', 0);
    ExpectValue('ProtOpEminent(0,0)', 1);
    ExpectValue('ProtSaveEmblem(1)', 4);
    Check(ProtectorateSaveBadge, 'Save badge activated');
  finally
    Ranger.ScriptShip := nil;
    Ranger.FreeInstance;
    Binding.FreeInstance;
    Galaxy.Rangers.Free;
  end;
end;

procedure TestProcurement;
var
  Engine: TEngine;
  I: Integer;
begin
  Ship.Id := 624;
  Ship.Inventory := TObjectList.Create;
  Engine := TEngine(TEngine.NewInstance);
  try
    Engine.ItemType := t_Engine;
    Engine.TechLevel := 3;
    Item.Id := 410;
    Ship.Inventory.Add(Engine);
    Ship.Inventory.Add(Item);
    ExpectValue('RenBuyDrop(624,0,44,44,3)', 1);
    ExpectValue('RenBuyDrop(624,410,44,44,3)', 1);
    Check(TakeRenovationDrop(Ship, Ship) = nil, 'Other killer cannot consume a request');
    Check(TakeRenovationDrop(Player, Ship) = Item, 'Exact item beats fallback');
    Check(TakeRenovationDrop(Player, Ship) = nil, 'A request is consumed once');
    ExpectValue('RenBuyDrop(624,999,44,44,4)', 1);
    Check(TakeRenovationDrop(Player, Ship) = nil, 'Insufficient level');
    ExpectValue('RenBuyDrop(624,999,44,44,3)', 1);
    Engine.NoDropFlag := 1;
    Check(TakeRenovationDrop(Player, Ship) = nil, 'Protected fallback');
    Engine.NoDropFlag := 0;
    ExpectValue('RenBuyDrop(624,999,44,44,3)', 1);
    Check(TakeRenovationDrop(Player, Ship) = Engine, 'Eligible fallback');
    for I := 1 to 8 do
      ExpectValue('RenBuyDrop(' + IntToStr(I) + ',0,44,44,3)', I);
    ExpectValue('RenBuyDrop(624,410,44,44,3)', 8);
    Check(TakeRenovationDrop(Player, Ship) = nil, 'Request limit');
    ExpectValue('RenBuyDrop(0,0,0,0,0)', 0);
    ExpectValue('RenBuyDrop(624,410,44,44,3)', 1);
    ExpectValue('LoadReset(0)', 1);
    Check(TakeRenovationDrop(Player, Ship) = nil, 'Load clears temporary requests');
  finally
    Ship.Inventory.Clear;
    FreeAndNil(Ship.Inventory);
    Engine.FreeInstance;
  end;
end;

procedure TestRenovation;
var
  Station: TRuins;
  Response: WideString;
  Gun: TWeapon;
begin
  Station := TRuins(TRuins.NewInstance);
  Gun := TWeapon(TWeapon.NewInstance);
  try
    Station.Id := 703;
    Station.TypeId := rstDominion;
    Station.CurrentStar := Star;
    Scope.Add('Base', vkDword).SetDword(PtrUInt(Station));
    Galaxy.CurrentTurn := 401;
    ExpectValue('RenSab(-1,0,"") & 512', 512);
    ExpectValue('RenSabOpen(703)', 512);
    Player.EnemyShip := Station;
    Check(Station.CanDock(Player), 'Sabotage mission entry');
    Check(Station.CheckDockingPermission(Player, Response) and (Response = ''), 'Matching docking response');
    Check(not RenovationStationAccess(Station, Ship), 'Exception only for player');
    ExpectValue('RenSabOpen(0)', 512);
    Check(not Station.CanDock(Player), 'Ordinary enemy access restored');
    ExpectValue('RenSab(0,0,"Disabled")', 512);
    ExpectValue('RenSab(703,411,"")', 512);
    Check(RenovationStationCaption(Station) = 'Disabled', 'Default station caption');
    ExpectValue('RenSab(703,412,"EMP")', 512);
    Station.NoLanding := True;
    Station.WeaponCount := 1;
    Station.Weapons[1] := Gun;
    Gun.Target := Player;
    Galaxy.CurrentTurn := 411;
    Station.AssignWeaponTargetsInStar;
    Check((Gun.Target = nil) and Station.NoLanding and (RenovationStationCaption(Station) = 'EMP'), 'Station disabled');
    ExpectValue('LoadReset(0)', 1);
    Check(not RenovationDisabled(Station), 'Save reload clears the transient station list');
    ExpectValue('RenSab(703,412,"EMP")', 512);
    Galaxy.CurrentTurn := 412;
    Check(not RenovationDisabled(Station) and not Station.NoLanding, 'Sabotage expired and landing restored');
    ExpectValue('RenReloc(1,703)', 1);
    Check(RenovationRelocating(Station), 'Station travel selected by id');
    ExpectValue('RenReloc(2,0)', 0);
    ExpectValue('RenReloc(1,0)', 1);
    Check(not RenovationRelocating(Station), 'Travel reset');
    Star.Ships.Add(Ship);
    Player.CurrentStar := Star;
    Player.Position.X := 0;
    Player.Position.Y := 0;
    Ship.Position.Y := 0;
    Ship.Position.X := 200;
    ExpectValue('RenWatch(1,Star)', 1);
    RenovationPlayerDay;
    ExpectValue('RenWatch(0,0)', 1);
    ExpectValue('RenSpy(1,Ship)', 1);
    RenovationMovement(Ship);
    ExpectValue('RenSpy(3,0)', 1);
    Ship.Position.X := 201;
    RenovationMovement(Ship);
    Ship.Position.X := 10;
    RenovationMovement(Ship);
    ExpectValue('RenSpy(3,0)', 0);
    ExpectValue('RenSpy(2,0)', 0);
    ExpectValue('RenSpy(2,0)', 1);
    ExpectImportError('Value = RenSpy(1,Item);', 'Unknown ship token');
    ExpectValue('RenSpy(1,0)', 1);
  finally
    Star.Ships.Clear;
    Player.CurrentStar := nil;
    Player.EnemyShip := nil;
    Gun.FreeInstance;
    Station.FreeInstance;
  end;
end;

procedure TestTerritory;
var
  Station, Victim: TShip;
  Party, Coalition, Dominators, Pirates, Custom: Boolean;
begin
  Galaxy.Rangers := TList.Create;
  Galaxy.Rangers.Add(Player);
  Galaxy.Scripts := TList.Create;
  Star.Constellation := TConstellation(TConstellation.NewInstance);
  Star.Constellation.Id := 5;
  Star.Id := 501;
  Planet.Warriors := TObjectList.Create;
  Star.Planets.Add(Planet);
  Station := TShip(TShip.NewInstance);
  Victim := TShip(TShip.NewInstance);
  Station.RangerRelations := TList.Create;
  try
    Station.TypeNameOverrideKey := 'ProtScience';
    Check(not ProtectorateScienceWindow(Station), 'Science window starts disabled');
    ExpectValue('ProtSpaceWin()', 1);
    Check(ProtectorateScienceWindow(Station), 'Science window for Protectorate');
    Station.TypeNameOverrideKey := 'ProtScienceOther';
    Check(not ProtectorateScienceWindow(Station), 'Unrelated station retains default background');
    Station.TypeNameOverrideKey := '';
    ExpectValue('ProtMapInit()', 1);
    ExpectValue('ProtTerrName("MapProtectorate")', 15);
    ExpectValue('ProtTerrSet("501")', 1);
    ExpectValue('ProtTerrMode(1)', 1);
    Star.ControlFaction := sfCoalition;
    Check((ProtectorateMapColor(Star) = 'MapProtectorate') and (Star.Status.CustomFaction = ''), 'Map override only');
    ExpectValue('ProtTypeInit()', 2);
    ExpectValue('ProtTypeSet(41,1)', 1);
    Check(ProtectorateTypeKey(41) = 'ProtKC', 'Command center');
    ExpectValue('ProtTypeSet(41,2)', 1);
    Check(ProtectorateTypeKey(41) = 'ProtHead', 'HQ replaces command center');
    ExpectValue('ProtTypeClear()', 0);
    Check(ProtectorateTypeKey(41) = '', 'Station type removed');
    Player.PilotRace := oiHuman;
    Station.PilotRace := oiHuman;
    Station.CurrentStar := Star;
    Station.TypeId := rstMedicalBase;
    Station.CurrentStanding := ssCoalitionMilitary;
    Station.RangerRelations.Add(nil);
    Star.Ships.Add(Station);
    Station.EnemyShip := Player;
    ExpectValue('ProtStRelFix()', 0);
    Station.EnemyShip := nil;
    ExpectValue('ProtStRelFix()', 1);
    Check(PtrUInt(Station.RangerRelations[0]) = 100, 'Station/player race baseline');
    ExpectValue('ProtStRelFix()', 0);
    ExpectValue('ProtTerrSet("")', 0);
    Check(ProtectorateMapColor(Star) = '', 'Territory lost');
    Station.TypeId := rstMilitaryBase;
    ExpectValue('ProtNstMode(0)', 0);
    ExpectValue('ProtStarHolders(Star)', 34);
    ExpectValue('ProtNstMode(1)', 1);
    ExpectValue('ProtStarHolders(Star)', 2);
    ExpectValue('ProtWbAtk(10)', 2);
    ExpectValue('ProtWbAtk(-1)', 2);
    Station.TypeId := stWarrior;
    ExpectValue('ProtMercKill(1)', 3);
    ExpectValue('ProtNewsInit()', 3);
    Victim.TypeId := stKling;
    Victim.CurrentStar := Star;
    Victim.CurrentStanding := ssDominator;
    Galaxy.CurrentTurn := 101;
    Planet.RaceId := oiHuman;
    Star.ControlFaction := sfDominators;
    Planet.OwnerId := oiDominator;
    ExpectValue('ProtKill(5,0,5)', 5);
    ProtectorateRecordKill(Player, Victim);
    ExpectValue('ProtKill(2,Star,1)', 1);
    Star.UpdateControlFaction;
    Check((Star.ControlFaction = sfCoalition) and (Planet.OwnerId = oiHuman), 'Liberated system');
    ExpectValue('ProtKill(1,Star,0)', 1);
    Inc(Galaxy.CurrentTurn);
    ExpectValue('ProtKill(1,Star,0)', 1);
    Inc(Galaxy.CurrentTurn);
    ExpectValue('ProtKill(1,Star,0)', -1);
    Star.ControlFaction := sfDominators;
    ProtectorateRecordKill(Player, Victim);
    ProtectorateRecordKill(Station, Victim);
    Star.UpdateControlFaction;
    ExpectValue('ProtKill(1,Star,0)', 0);
    ExpectValue('ProtKill(5,0,4)', 4);
    Star.ControlFaction := sfDominators;
    ProtectorateRecordKill(Player, Victim);
    Star.UpdateControlFaction;
    ExpectValue('ProtKill(1,Star,0)', 0);
    Star.Ships.Add(Player);
    Player.CurrentSystemKills.Dominator := 8;
    ExpectValue('ProtKill(2,Star,1)', 8);
    ExpectValue('ProtKill(6,Star,0)', 1);
    ExpectValue('ProtKill(2,Star,1)', 0);
    Star.Ships.Remove(Player);
    Station.CurrentStanding := ssPirateMilitary;
    Star.Ships.Add(Ship);
    Star.GetControlPresence(Party, Coalition, Dominators, Pirates, Custom);
    Check(Pirates and not Custom, 'Pirate claim wins the contest');
    Inc(Galaxy.CurrentTurn, 2);
    Star.GetControlPresence(Party, Coalition, Dominators, Pirates, Custom);
    Check(Pirates and Custom, 'Temporary contest decision expired');
    ExpectValue('ProtKill(0,0,0)', 1);
    ExpectValue('ProtKill(1,Star,0)', -1);
  finally
    Star.Ships.Clear;
    Star.Planets.Clear;
    FreeAndNil(Planet.Warriors);
    Star.Constellation.FreeInstance;
    Star.Constellation := nil;
    Station.RangerRelations.Free;
    Station.FreeInstance;
    Victim.FreeInstance;
    FreeAndNil(Galaxy.Scripts);
    FreeAndNil(Galaxy.Rangers);
  end;
end;

procedure TestFleet(Transport: TShip);
var
  Expired, Future, Ordinary: TItem;
  PreviousStar: TStar;
begin
  Galaxy.Planets := TList.Create;
  Galaxy.Planets.Add(Planet);
  Planet.EquipmentShop := TObjectList.Create;
  PreviousStar := Player.CurrentStar;
  try
    Expired := TItem.Create;
    Future := TItem.Create;
    Ordinary := TItem.Create;
    Expired.Position.X := -1000000 - Galaxy.CurrentTurn;
    Future.Position.X := Expired.Position.X - 1;
    Ordinary.Position.X := -20;
    Planet.EquipmentShop.Add(Expired);
    Planet.EquipmentShop.Add(Future);
    Planet.EquipmentShop.Add(Ordinary);
    ExpectValue('ProtFleetShopDaily()', 1);
    Check((Planet.EquipmentShop.Count = 2) and (Planet.EquipmentShop[0] = Future), 'Fleet stock retained until expiry');
    Inc(Galaxy.CurrentTurn);
    ExpectValue('ProtFleetShopDaily()', 1);
    Check((Planet.EquipmentShop.Count = 1) and (Planet.EquipmentShop[0] = Ordinary), 'Ordinary stock retained');
    Player.CurrentStar := Star;
    ExpectValue('ProtFleetAdopt() == 0', 1);
    Transport.CurrentPlanet := Planet;
    ExpectValue('ProtFleetAdopt() == Transport', 1);
    Transport.CurrentPlanet := nil;
    Player.CurrentStar := nil;
    ExpectValue('ProtFleetAdopt() == Transport', 1);
    Transport.ScriptShip := Ship.ScriptShip;
    Transport.TypeNameOverrideKey := 'ProtFleetE';
    Check(FleetTargetsAllowed(Transport), 'Normal transport behavior before fleet initialization');
    ExpectValue('ProtFlagRehomed()', -2);
    ExpectValue('ProtFleetInit()', 3);
    ExpectValue('ProtFlagRehomed()', 0);
    Planet.CustomFaction := 'Protectorate';
    ExpectValue('ProtBigOwn(1)', 1);
    Check(FlagshipSource(Planet) = Planet, 'Explicit player flagship purchase stays local');
    ExpectValue('ProtBigOwn(0)', 1);
    Check(FlagshipSource(Planet) = Star.StarDistances[0].Star.Planets[0], 'Coalition purchase moves outside the territory');
    Planet.CustomFaction := '';
    ExpectValue('ProtFleetAdopt() == 0', 1);
    ExpectValue('ProtOpParam(9,100)', 1);
    ExpectValue('ProtOpParam(10,1)', 1);
    ExpectValue('ProtOpParam(11,2)', 1);
    ExpectValue('ProtOpParam(12,3)', 1);
    ExpectValue('ProtFleetPick(1,0) == 0', 1);
    ExpectValue('ProtOpParam(10,2)', 1);
    ExpectValue('ProtFleetPick(1,3) == 0', 1);
    ExpectValue('ProtFleetPick(1,0) == Planet', 1);
    ExpectValue('ProtFleetPick(0,0) == 0', 1);
    ExpectValue('ProtOpParam(9,0)', 1);
    ExpectValue('ProtFleetPick(1,0) == 0', 1);
    Transport.Order := soFollowShip;
    Transport.OrderTarget := Player;
    Check(not FleetTargetsAllowed(Transport) and HandleFleetCombat(Transport), 'Unassigned explorer avoids combat');
    Check(Transport.Order = soNone, 'Explorer abandons pursuit');
    TScriptShip(Ship.ScriptShip).Data[3] := 1;
    Check(FleetTargetsAllowed(Transport), 'Attack order enables explorer combat');
    TScriptShip(Ship.ScriptShip).Data[3] := 0;
    Transport.TypeNameOverrideKey := 'AnotherMod';
    Check(FleetTargetsAllowed(Transport) and not HandleFleetCombat(Transport), 'Unrelated transport still uses ordinary AI');
  finally
    Transport.ScriptShip := nil;
    Transport.TypeNameOverrideKey := '';
    Transport.CurrentPlanet := nil;
    Player.CurrentStar := PreviousStar;
    FreeAndNil(Planet.EquipmentShop);
    FreeAndNil(Galaxy.Planets);
  end;
end;

procedure TestCivilian;
var
  Transport: TShip;
  Outside: TStar;
  Destination: TPlanet;
begin
  Outside := TStar.Create;
  Destination := TPlanet(TPlanet.NewInstance);
  Transport := TShip(TShip.NewInstance);
  Transport.MovementPath := TSPath.Create;
  try
    Star.Id := 51;
    Outside.Id := 52;
    Outside.Position.X := 10;
    Star.Planets.Add(Planet);
    Outside.Planets.Add(Destination);
    Destination.OwnerId := oiHuman;
    Destination.CurrentStar := Outside;
    Planet.CurrentStar := Star;
    Planet.HomeTransportCount := 1;
    Transport.TypeId := stTransport;
    Transport.HomePlanet := Planet;
    Transport.CurrentStar := Star;
    Transport.Speed := 500;
    SetLength(Star.StarDistances, 1);
    Star.StarDistances[0].Star := Outside;
    Star.Ships.Add(Transport);
    Scope.Add('Transport', vkDword).SetDword(PtrUInt(Transport));
    ExpectValue('ProtTerrSet("51")', 1);
    TestFleet(Transport);
    Transport.ScriptShip := Ship.ScriptShip;
    ExpectValue('ProtCivStray(0) == 0', 1);
    Transport.ScriptShip := nil;
    ExpectValue('ProtCivStray(0) == Transport', 1);
    Destination.CustomFaction := 'SubFactionProtectorate';
    ExpectValue('ProtCivAway(Transport) == 0', 1);
    Destination.CustomFaction := '';
    ExpectValue('ProtCivAway(Transport) != 0', 1);
    Check((Planet.HomeTransportCount = 0) and (Destination.HomeTransportCount = 1)
        and (Transport.HomePlanet = Destination), 'Civilian resettlement');
    ExpectValue('ProtCivStray(0) == 0', 1);
    ExpectValue('ProtCivGuest(0) == 0', 1);
    Transport.Order := soLand;
    Transport.OrderTarget := Planet;
    ExpectValue('ProtCivGuest(0) == Transport', 1);
    ExpectValue('ProtCivClear(Transport)', 1);
    Check(Transport.Order = soNone, 'Transport order cleared');
    Transport.EnemyShip := Player;
    ExpectValue('ProtCivGuest(0) == Transport', 1);
    ExpectValue('ProtCivKick(Transport)', 1);
    Check((Transport.EnemyShip = nil) and (Transport.Order = soJump) and (Transport.OrderTarget = Outside), 'Guest departure');
    ExpectValue('ProtCivGuest(0) == 0', 1);
    ExpectValue('ProtTerrSet("")', 0);
  finally
    Star.StarDistances := nil;
    Star.Planets.Clear;
    Star.Ships.Clear;
    Outside.Planets.Clear;
    Transport.MovementPath.Free;
    Transport.FreeInstance;
    Destination.FreeInstance;
    Outside.Free;
  end;
end;

procedure TestArmy;
var
  Enemy, Interior: TStar;
  Home: TPlanet;
begin
  Star.Id := 51;
  Enemy := TStar.Create;
  Interior := TStar.Create;
  Home := TPlanet(TPlanet.NewInstance);
  Home.Warriors := TObjectList.Create;
  try
    Interior.Id := 52;
    Enemy.Id := 53;
    Galaxy.Stars.Add(Interior);
    Galaxy.Stars.Add(Enemy);
    Home.OwnerId := oiHuman;
    Home.Radius := 61;
    Home.CurrentStar := Interior;
    Interior.Planets.Add(Home);
    SetLength(Interior.StarDistances, 1);
    Interior.StarDistances[0].Star := Enemy;
    Interior.StarDistances[0].Distance := 50;
    Star.Planets.Add(Planet);
    Planet.Radius := 81;
    SetLength(Star.StarDistances, 2);
    Star.StarDistances[0].Star := Interior;
    Star.StarDistances[0].Distance := 2;
    Star.StarDistances[1].Star := Enemy;
    Star.StarDistances[1].Distance := 10;
    ExpectValue('ProtTerrSet("51,52")', 2);
    ExpectValue('ProtFrontDist(Star)', 10);
    ExpectValue('ProtArmyPlan(2,1,15,2,10)', 2);
    ExpectValue('ProtArmyPlanStar(0) == Star', 1);
    ExpectValue('ProtArmyPlanPlanet(0) == Planet', 1);
    ExpectValue('ProtArmyPlanInfo(0,0)', 6);
    ExpectValue('ProtArmyPlanInfo(0,3)', 10);
    ExpectValue('ProtArmyPlanNeed(0)', 10);
    ExpectValue('ProtArmyPlanNeed(1)', 1);
    ExpectValue('ProtArmyPlanDest(1)', 0);
    ExpectValue('ProtArmyPlanAdj(0,1)', 1);
    ExpectValue('ProtArmyPlanNeed(0)', 9);
    ExpectValue('ProtArmyPlan(2,0,15,2,20)', 2);
    ExpectValue('ProtArmyPlanNeed(0)', 10);
    ExpectValue('ProtArmyPlan(2,2,15,2,20)', 2);
    ExpectValue('ProtArmyPlanNeed(0)', 14);
    ExpectValue('ProtArmyFree(Ship)', 1);
    Ship.InHyperspace := True;
    ExpectValue('ProtArmyFree(Ship)', 0);
    Ship.InHyperspace := False;
    ExpectImportError('Value = ProtArmyLand(Item);', 'Invalid object handle');
    SetLength(HullSeriesDefinitions, 3);
    try
      HullSeriesDefinitions[2].SystemName := 'ProtHull9001';
      ExpectValue('ProtHullInit()', 1);
      ExpectValue('ProtHullKind(101)', 2);
      ExpectValue('ProtHullKind(107)', -1);
      ExpectValue('ProtHullKind(1)', 1);
      Check(Ship.SelectRandomHullSeries = 2, 'Ship uses Protectorate hull series');
      ExpectValue('ProtHullKind(0)', 0);
      Check(ProtectorateHullSeries = -2, 'Default hull series picker restored');
    finally
      HullSeriesDefinitions := nil;
    end;
    ExpectValue('ProtFire(-1)', 2);
    ExpectValue('ProtFire(0)', -1);
    Ship.TypeNameOverrideKey := 'PlayerMercScout';
    TScriptShip(Ship.ScriptShip).Hit := True;
    Ship.Id := 134;
    RecordProtectorateHit(Ship);
    RecordProtectorateHit(Ship);
    ExpectValue('ProtFire(0)', 1);
    ExpectValue('ProtFire(1)', 134);
    Check(not TScriptShip(Ship.ScriptShip).Hit, 'No double handling of a player mercenary');
    ExpectValue('ProtFire(-2)', 0);
    ExpectValue('ProtFire(0)', 0);
    ExpectValue('ProtTerrSet("")', 0);
    ExpectValue('ProtArmyPlan(1,2,3,4,5)', 0);
  finally
    Ship.TypeNameOverrideKey := '';
    Star.Planets.Clear;
    SetLength(Star.StarDistances, 0);
    Galaxy.Stars.Remove(Interior);
    Galaxy.Stars.Remove(Enemy);
    Interior.Planets.Clear;
    Home.Warriors.Free;
    Home.FreeInstance;
    Interior.Free;
    Enemy.Free;
  end;
end;

procedure TestLootAndGarrison;
begin
  ExpectValue('ProtOwnBadge(14)', 1);
  Check(ProtectorateSeriesItem(15), 'Hull badge module');
  ExpectValue('ProtDropBoxOn()', 3);
  ExpectValue('ProtTerrMode(1)', 1);
  Item.Position.X := -125.25;
  Item.Position.Y := 615;
  OtherItem.Position := Item.Position;
  MarkProtectorateLoot(Ship, 7854, Item.Position, OtherItem.Position);
  Check(ProtectorateContainer(7854, Item.Position, 29) = 'Protectorate0', 'Small faction container');
  Check(ProtectorateContainer(7854, OtherItem.Position, 100) = 'Protectorate3', 'Destination signature');
  Check(ProtectorateContainer(7855, Item.Position, 100) = '', 'Unrelated item');
  Galaxy.Planets := TList.Create;
  Galaxy.Planets.Add(Planet);
  Planet.Warriors := TObjectList.Create;
  try
    Planet.Warriors.Add(Ship);
    Ship.HomePlanet := Planet;
    Ship.CurrentPlanet := nil;
    Star.Ships.Add(Ship);
    ExpectValue('ProtGhostFix(1)', 0);
    ExpectValue('ProtArmyStray(0) == Ship', 1);
    ExpectValue('ProtArmyLand(Ship)', 0);
    Star.Ships.Clear;
    ExpectValue('ProtGhostFix(1)', 1);
    Check((Ship.CurrentPlanet = Planet) and (Ship.CurrentStar = Star), 'Missing garrison restored to home');
    ExpectValue('ProtGhostFix(0)', 1);
    ExpectValue('ProtGhostFix(1)', 0);
  finally
    Ship.CurrentPlanet := nil;
    Ship.HomePlanet := nil;
    Planet.Warriors.Clear;
    FreeAndNil(Planet.Warriors);
    FreeAndNil(Galaxy.Planets);
  end;
end;

procedure TestPower(Other: TShip);
var
  First, Second: TWeapon;
begin
  First := TWeapon(TWeapon.NewInstance);
  Second := TWeapon(TWeapon.NewInstance);
  try
    // Isolate the aggregate calculation with equal cached strength and no hull.
    Galaxy.AverageRangerStrength := 6;
    Ship.Strength := 100;
    Other.Strength := 100;
    Ship.Speed := 300;
    Other.Speed := 300;
    First.Range := 200;
    Second.Range := 200;
    Ship.WeaponCount := 1;
    Ship.Weapons[1] := First;
    Other.WeaponCount := 1;
    Other.Weapons[1] := Second;
    ExpectValue('ProtPwBegin(Star,1,0)', 1);
    ExpectValue('ProtPwUnits(1)', 1000);
    ExpectValue('ProtPwChance()', 0);
    ExpectValue('ProtPwAdd(Ship)', 500);
    ExpectValue('ProtPwStar(Star,4)', 0);
    ExpectValue('ProtPwStar(Star,9)', 1000);
    ExpectValue('ProtPwChance()', 500);
    ExpectValue('ProtPwAddTo(Ship,0)', 800);
    ExpectValue('ProtPwUnits(0)', 2000);
    ExpectValue('ProtPwInfo(0)', 1);
    ExpectValue('ProtPwInfo(1)', 2);
    ExpectValue('ProtPwRatio(Ship,Visitor)', 100);
    ExpectValue('ProtPwClear(500)', 1);
    ExpectValue('ProtPwAdd(Ship)', 1000);
    ExpectValue('ProtPwAddTo(Visitor,1)', 167);
    First.Range := 400;
    ExpectValue('ProtPwBegin(Star,1,0)', 1);
    ExpectValue('ProtPwAdd(Ship)', 556);
    Ship.Speed := 600;
    ExpectValue('ProtPwBegin(Star,1,0)', 1);
    ExpectValue('ProtPwAdd(Ship)', 571);
    Other.WeaponCount := 0;
    ExpectValue('ProtPwBegin(Star,1,0)', 0);
    ExpectValue('ProtPwRatio(Visitor,Ship)', 0);
    ExpectValue('ProtPwClear(0)', 1);
  finally
    Ship.WeaponCount := 0;
    Other.WeaponCount := 0;
    Ship.Weapons[1] := nil;
    Other.Weapons[1] := nil;
    First.FreeInstance;
    Second.FreeInstance;
    Galaxy.AverageRangerStrength := 200;
  end;
end;

procedure TestFaction;
var
  Binding: TScriptShip;
  Other: TShip;
  PreviousGalaxy: TGalaxy;
begin
  PreviousGalaxy := Galaxy;
  Galaxy := TGalaxy(TGalaxy.NewInstance);
  Galaxy.Stars := TObjectList.Create;
  Galaxy.Stars.Add(Star);
  Binding := TScriptShip(TScriptShip.NewInstance);
  Other := TShip(TShip.NewInstance);
  try
    ExpectValue('ProtTerronLock(1)', -1);
    Check(Galaxy.TerronWeaponLockTurn = -1, 'Terron targeting disabled');
    ExpectValue('ProtTerronLock(1)', -1);
    ExpectValue('ProtTerronLock(0)', 0);
    Galaxy.TerronWeaponLockTurn := 452;
    ExpectValue('ProtTerronLock(1)', 452);
    ExpectValue('ProtTerronLock(0)', 452);
    Galaxy.TerronWeaponLockTurn := 0;
    Check(ConsumeKellerProtection(True), 'Default Keller protection');
    ExpectValue('ProtKellerMortal(1)', 1);
    ExpectValue('ProtKellerMortal(-1)', 1);
    Check(not ConsumeKellerProtection(True), 'One lethal hit bypasses Keller protection');
    Check(ConsumeKellerProtection(True), 'Keller protection restored');
    ExpectValue('ProtKellerMortal(1)', 1);
    Check(not ConsumeKellerProtection(False), 'Other ships are mortal');
    Check(ConsumeKellerProtection(True), 'Other lethal hit consumed the override');
    ExpectValue('ProtKellerMortal(1)', 1);
    ExpectValue('ProtKellerMortal(0)', 1);
    Check(ConsumeKellerProtection(True), 'Keller override revoked');
    Ship.ScriptShip := Binding;
    Ship.CurrentStanding := ssCustom;
    Ship.TypeId := stWarrior;
    Ship.CurrentStar := Star;
    Other.TypeId := stWarrior;
    Other.CurrentStanding := ssCoalitionMilitary;
    Other.CurrentStar := Star;
    Star.Ships.Add(Ship);
    Star.Ships.Add(Other);
    Star.Status.CustomFaction := '';
    Planet.OwnerId := oiHuman;
    Player.TypeId := stRanger;
    Player.CurrentStanding := ssCoalitionActive;
    Binding.StateText := 'SubFactionProtectorateFixedStanding';
    ExpectValue('ProtStarPresence(Star)', -1);
    ExpectValue('ProtFactionInit() & 131', 131);
    ExpectValue('ProtFactionRefresh()', 0);
    ExpectValue('ProtStarCount(Star)', 65537);
    ExpectValue('ProtStarPresence(Star)', 3);
    Other.InHyperspace := True;
    ExpectValue('ProtStarCount(Star)', 65536);
    Other.InHyperspace := False;
    Binding.StateText := 'Protectorate';
    ExpectValue('ProtFactionRefresh()', 1);
    Check(Player.RelationToShip(Other) = 0, 'Coalition becomes hostile during war');
    Check(Player.RelationToShip(Ship) = 100, 'Protectorate is allied during war');
    Other.OwnerId := oiHuman;
    Other.EnemyShip := Ship;
    Ship.EnemyShip := Other;
    ExpectValue('ProtTruceSweep(1)', 0);
    ExpectValue('ProtTruceSweep(0)', 2);
    Check((Other.EnemyShip = nil) and (Ship.EnemyShip = nil), 'Truce clears mutual hostility');
    Scope.Add('Picked', vkDword);
    Scope.Add('Visitor', vkDword).SetDword(PtrUInt(Other));
    Galaxy.AverageRangerStrength := 200;
    Ship.Strength := 200;
    Other.Strength := 101;
    ExpectValue('ProtShipStrength(Ship)', 100);
    ExpectValue('ProtShipStrength(Visitor)', 51);
    ExpectValue('ProtStarStrength(Star,0)', 51);
    ExpectValue('ProtStarStrength(Star,3)', 0);
    Other.CurrentPlanet := Planet;
    Planet.Warriors := TObjectList.Create;
    try
      Planet.Warriors.Add(Other);
      Star.Planets.Add(Planet);
      ExpectValue('ProtStarStrength(Star,0)', 51);
      Planet.CustomFaction := 'Protectorate';
      ExpectValue('ProtStarStrength(Star,0)', 0);
    finally
      Star.Planets.Clear;
      Planet.Warriors.Clear;
      FreeAndNil(Planet.Warriors);
      Planet.CustomFaction := '';
      Other.CurrentPlanet := nil;
    end;
    Other.InHyperspace := True;
    ExpectValue('ProtStarStrength(Star,0)', 0);
    Other.InHyperspace := False;
    Other.Strength := 1000000;
    ExpectValue('ProtShipStrength(Visitor)', 300000);
    TestPower(Other);
    ExpectValue('ProtMercPick(Ship,Star,0,-1) == 0', 1);
    ExecuteScriptText('Picked = ProtMercPick(Ship,Star,1,-1);', Scope);
    Check(Scope.GetVarNE('Picked').GetDword = PtrUInt(Other), 'Coalition war selects a hostile defender');
    Other.TypeId := rstBusinessCenter;
    ExpectValue('ProtMercPick(Ship,Star,1,-1) == 0', 1);
    Other.TypeId := stWarrior;
    Other.CurrentStanding := ssPirateMilitary;
    ExpectValue('ProtMercPick(Ship,Star,1,-1) == 0', 1);
    ExpectValue('ProtMercPick(Ship,Star,2,-1) == Visitor', 1);
    Other.CurrentStanding := ssDominator;
    ExpectValue('ProtMercPick(Ship,Star,0,-1) == Visitor', 1);
    Other.CurrentStanding := ssCoalitionMilitary;
    ExpectValue('ProtGuestSet(Visitor)', 1);
    Check(Player.RelationToShip(Other) = 100, 'Diplomatic guest');
    ExpectValue('ProtGuestSet(0)', 0);
    Check(Player.RelationToShip(Other) = 0, 'Guest exemption ended');
    ExpectValue('StarCustomFaction(Star, "Protectorate") == ""', 1);
    Check(Planet.RelationToShip(Player) = 100, 'Captured system welcomes player');
    Binding.StateText := 'SubFactionProtectorate';
    ExpectValue('ProtFactionRefresh()', 1);
    Star.Status.CustomFaction := '';
    ExpectValue('ProtFactionRefresh()', 0);
    ExpectValue('ProtFactionWar()', 0);
    Star.Ships.Remove(Ship);
    Binding.StateText := 'Protectorate';
    ExpectValue('ProtKCSet(Ship)', 1);
    ExpectValue('ProtFactionWar()', 1);
    ExpectValue('ProtKCSet(0)', 0);
    ExpectValue('ProtFactionWar()', 0);
    ExpectImportError('Value = ProtStarCount(Item);', 'Invalid object handle');
    Star.Ships.Clear;
    TestProcurement;
    TestRenovation;
    TestTerritory;
    TestArmy;
    InitializePathNodePool;
    try
      TestCivilian;
    finally
      FinalizePathNodePool;
    end;
    TestLootAndGarrison;
    TestOffensive;
    TestSideSwitch;
    TestCampaign;
  finally
    Star.Ships.Clear;
    Ship.ScriptShip := nil;
    Other.FreeInstance;
    Binding.FreeInstance;
    Galaxy.Stars.Clear;
    Galaxy.Stars.Free;
    Galaxy.FreeInstance;
    Galaxy := PreviousGalaxy;
  end;
end;

begin
  InitializeScriptEngine;
  SharedScriptVariables := TVarArrayEC.Create;
  Scope := TVarArrayEC.Create;
  GameDataConfig := TBlockParEC.Create;
  Definitions := GameDataConfig.AddChildBlock('ScriptLibs');
  // Use the real ship class and only initialize the list these imports access.
  // Full ship destruction requires an active galaxy.
  Ship := TShip(TShip.NewInstance);
  Ship.GuaranteedDeathDropItems := TObjectList.Create;
  Star := TStar.Create;
  Item := TItem.Create;
  OtherItem := TItem.Create;
  Player := TPlayer(TPlayer.NewInstance);
  Planet := TPlanet(TPlanet.NewInstance);
  OriginalEncodedPlayer := EncodedPlayer;
  EncodedPlayer := PtrUInt(Player) xor $B1CD15D3;
  try
    Scope.Add('Value', vkInt);
    Scope.Add('Star', vkDword).SetDword(PtrUInt(Star));
    Scope.Add('Ship', vkDword).SetDword(PtrUInt(Ship));
    Scope.Add('Item', vkDword).SetDword(PtrUInt(Item));
    Scope.Add('OtherItem', vkDword).SetDword(PtrUInt(OtherItem));
    Scope.Add('Planet', vkDword).SetDword(PtrUInt(Planet));
    for ImportVariable in Imports do
      Scope.Add(ImportVariable, vkEmpty);
    Definition := Definitions.AddChildBlock('ShuMercsHQRanks');
    Definition.AddParam('Path', RanksPath);
    Definition.AddParam('RankVersionAlias', 'int,ProtRanksVersion');
    Definition.AddParam('InvalidCountSignature', 'int,ProtRanksClear,int');
    Definition.AddParam('InvalidTypeSignature', 'int,ProtRanksSet,int,float');
    Definition := Definitions.AddChildBlock('ShuMercsRenDll');
    Definition.AddParam('Path', RenovationPath);
    Definition.AddParam('RenStarDays', 'int,RenStarDays,dword');
    Definition.AddParam('RenDropHas', 'int,RenDropHas,dword,dword');
    Definition.AddParam('RenDropTake', 'int,RenDropTake,dword,dword');
    Definition.AddParam('RenLoadReset', 'int,RenLoadReset,int');
    Definition.AddParam('RenTypeShow', 'int,RenTypeShow,int,str,str');
    Definition.AddParam('RenPlanetFloor', 'int,RenPlanetFloor,dword');
    Definition := Definitions.AddChildBlock('ShuMercsHQProt');
    Definition.AddParam('Path', CampaignPath);
    Definition.AddParam('InvalidCampaignSignature', 'int,ProtArmyPlan,str');
    Definition := Definitions.AddChildBlock('DifferentMod');
    Definition.AddParam('Path', 'Mods\DifferentMod\ShuMercs_Renovation.dll');

    ConfigureProtectorate(False);
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "ProtRanksInit");', 'disabled in CFG.TXT');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQProt", "ProtMapVersion");', 'disabled in CFG.TXT');
    Check(LoadScriptLibrary(RenovationPath) <> 0, 'Protectorate switch leaves ShuMercs enabled');
    ConfigureProtectorate(True);
    ConfigureRenovation(False);
    ExpectImportError('Value = ImportedFunction("ShuMercsRenDll", "RenLoadReset");', 'disabled in CFG.TXT');
    ConfigureRenovation(True);

    ExecuteScriptText(
        'ClearRank = ImportedFunction("ShuMercsHQRanks", "ProtRanksClear");'
        + 'CountRanks = ImportedFunction("ShuMercsHQRanks", "ProtRanksCount");'
        + 'SetRank = ImportedFunction("ShuMercsHQRanks", "ProtRanksSet");'
        + 'RemoveRank = ImportedFunction("ShuMercsHQRanks", "ProtRanksRemove");'
        + 'RankVersion = ImportedFunction("ShuMercsHQRanks", "RankVersionAlias");'
        + 'FactionVersion = ImportedFunction("ShuMercsHQRanks", "ProtFactionVersion");'
        + 'StarDays = ImportedFunction("ShuMercsRenDll", "RenStarDays");'
        + 'DropHas = ImportedFunction("ShuMercsRenDll", "RenDropHas");'
        + 'DropTake = ImportedFunction("ShuMercsRenDll", "RenDropTake");'
        + 'InitRanks = ImportedFunction("ShuMercsHQRanks", "ProtRanksInit");'
        + 'RankImages = ImportedFunction("ShuMercsHQRanks", "ProtRanksImages");'
        + 'WarInit = ImportedFunction("ShuMercsHQRanks", "ProtWarBarInit");'
        + 'WarShow = ImportedFunction("ShuMercsHQRanks", "ProtWarBarShow");'
        + 'WarBar = ImportedFunction("ShuMercsHQRanks", "ProtWarBar");'
        + 'SetEmblem = ImportedFunction("ShuMercsHQRanks", "ProtPlayerEmblem");'
        + 'LoadReset = ImportedFunction("ShuMercsRenDll", "RenLoadReset");'
        + 'TypeShow = ImportedFunction("ShuMercsRenDll", "RenTypeShow");'
        + 'RenHQGuard = ImportedFunction("ShuMercsRenDll", "RenHQGuard");'
        + 'RenCanDock = ImportedFunction("ShuMercsRenDll", "RenCanDock");'
        + 'ProtAltAdd = ImportedFunction("ShuMercsHQProt", "ProtAltAdd");'
        + 'ProtAltCond = ImportedFunction("ShuMercsHQProt", "ProtAltCond");'
        + 'ProtAltOn = ImportedFunction("ShuMercsHQProt", "ProtAltOn");'
        + 'ProtAltOwn = ImportedFunction("ShuMercsHQProt", "ProtAltOwn");'
        + 'ProtSeriesSet = ImportedFunction("ShuMercsHQProt", "ProtSeriesSet");'
        + 'ProtEconNews = ImportedFunction("ShuMercsHQProt", "ProtEconNews");'
        + 'ProtCallBlock = ImportedFunction("ShuMercsHQProt", "ProtCallBlock");'
        + 'ProtScoreMark = ImportedFunction("ShuMercsHQProt", "ProtScoreMark");'
        + 'ProtSelfFollow = ImportedFunction("ShuMercsHQProt", "ProtSelfFollow");'
        + 'ProtTerrSet = ImportedFunction("ShuMercsHQProt", "ProtTerrSet");'
        + 'ProtTerrMode = ImportedFunction("ShuMercsHQProt", "ProtTerrMode");'
        + 'ProtTerrHasDll = ImportedFunction("ShuMercsHQProt", "ProtTerrHasDll");'
        + 'ProtBountyLine = ImportedFunction("ShuMercsHQProt", "ProtBountyLine");'
        + 'ProtMercKill = ImportedFunction("ShuMercsHQProt", "ProtMercKill");'
        + 'ProtRelInit = ImportedFunction("ShuMercsHQProt", "ProtRelInit");'
        + 'ProtRelSet = ImportedFunction("ShuMercsHQProt", "ProtRelSet");'
        + 'RenKit = ImportedFunction("ShuMercsRenDll", "RenKit");'
        + 'RenSquad = ImportedFunction("ShuMercsRenDll", "RenSquad");'
        + 'RenEmployer = ImportedFunction("ShuMercsRenDll", "RenEmployer");'
        + 'ProtKill = ImportedFunction("ShuMercsHQProt", "ProtKill");'
        + 'ProtMapVersion = ImportedFunction("ShuMercsHQProt", "ProtMapVersion");'
        + 'ProtExeOk = ImportedFunction("ShuMercsHQProt", "ProtExeOk");'
        + 'ProtStarPresence = ImportedFunction("ShuMercsHQRanks", "ProtStarPresence");'
        + 'ProtStarCount = ImportedFunction("ShuMercsHQRanks", "ProtStarCount");'
        + 'ProtFactionInit = ImportedFunction("ShuMercsHQRanks", "ProtFactionInit");'
        + 'ProtFactionRefresh = ImportedFunction("ShuMercsHQRanks", "ProtFactionRefresh");'
        + 'ProtFactionWar = ImportedFunction("ShuMercsHQRanks", "ProtFactionWar");'
        + 'ProtGuestSet = ImportedFunction("ShuMercsHQRanks", "ProtGuestSet");'
        + 'ProtKCSet = ImportedFunction("ShuMercsHQRanks", "ProtKCSet");'
        + 'ProtOffInit = ImportedFunction("ShuMercsHQProt", "ProtOffInit");'
        + 'ProtOffNew = ImportedFunction("ShuMercsHQProt", "ProtOffNew");'
        + 'ProtOffAdd = ImportedFunction("ShuMercsHQProt", "ProtOffAdd");'
        + 'ProtOffStart = ImportedFunction("ShuMercsHQProt", "ProtOffStart");'
        + 'ProtOffShips = ImportedFunction("ShuMercsHQProt", "ProtOffShips");'
        + 'ProtOffCount = ImportedFunction("ShuMercsHQProt", "ProtOffCount");'
        + 'ProtNewsInit = ImportedFunction("ShuMercsHQProt", "ProtNewsInit");'
        + 'ProtNewsMute = ImportedFunction("ShuMercsHQProt", "ProtNewsMute");'
        + 'ProtOpInit = ImportedFunction("ShuMercsHQProt", "ProtOpInit");'
        + 'ProtOpMode = ImportedFunction("ShuMercsHQProt", "ProtOpMode");'
        + 'ProtOpParam = ImportedFunction("ShuMercsHQProt", "ProtOpParam");'
        + 'ProtOpEminent = ImportedFunction("ShuMercsHQProt", "ProtOpEminent");'
        + 'ProtOpTitlePick = ImportedFunction("ShuMercsHQProt", "ProtOpTitlePick");'
        + 'ProtSaveEmblem = ImportedFunction("ShuMercsHQProt", "ProtSaveEmblem");'
        + 'ProtOwnBadge = ImportedFunction("ShuMercsHQProt", "ProtOwnBadge");'
        + 'ProtDropBoxOn = ImportedFunction("ShuMercsHQProt", "ProtDropBoxOn");'
        + 'ProtGhostFix = ImportedFunction("ShuMercsHQProt", "ProtGhostFix");'
        + 'ProtMapInit = ImportedFunction("ShuMercsHQProt", "ProtMapInit");'
        + 'ProtTerrName = ImportedFunction("ShuMercsHQProt", "ProtTerrName");'
        + 'ProtTypeInit = ImportedFunction("ShuMercsHQProt", "ProtTypeInit");'
        + 'ProtTypeSet = ImportedFunction("ShuMercsHQProt", "ProtTypeSet");'
        + 'ProtTypeClear = ImportedFunction("ShuMercsHQProt", "ProtTypeClear");'
        + 'ProtStRelFix = ImportedFunction("ShuMercsHQProt", "ProtStRelFix");'
        + 'ProtStarHolders = ImportedFunction("ShuMercsHQProt", "ProtStarHolders");'
        + 'ProtNstMode = ImportedFunction("ShuMercsHQProt", "ProtNstMode");'
        + 'ProtWbAtk = ImportedFunction("ShuMercsHQProt", "ProtWbAtk");'
        + 'RenSab = ImportedFunction("ShuMercsRenDll", "RenSab");'
        + 'RenSabOpen = ImportedFunction("ShuMercsRenDll", "RenSabOpen");'
        + 'RenWatch = ImportedFunction("ShuMercsRenDll", "RenWatch");'
        + 'RenReloc = ImportedFunction("ShuMercsRenDll", "RenReloc");'
        + 'RenSpy = ImportedFunction("ShuMercsRenDll", "RenSpy");'
        + 'ProtArmyPlanStar = ImportedFunction("ShuMercsHQProt", "ProtArmyPlanStar");'
        + 'ProtArmyPlanPlanet = ImportedFunction("ShuMercsHQProt", "ProtArmyPlanPlanet");'
        + 'ProtArmyPlanInfo = ImportedFunction("ShuMercsHQProt", "ProtArmyPlanInfo");'
        + 'ProtArmyPlanNeed = ImportedFunction("ShuMercsHQProt", "ProtArmyPlanNeed");'
        + 'ProtArmyPlanDest = ImportedFunction("ShuMercsHQProt", "ProtArmyPlanDest");'
        + 'ProtArmyPlanAdj = ImportedFunction("ShuMercsHQProt", "ProtArmyPlanAdj");'
        + 'ProtArmyFree = ImportedFunction("ShuMercsHQProt", "ProtArmyFree");'
        + 'ProtArmyLand = ImportedFunction("ShuMercsHQProt", "ProtArmyLand");'
        + 'ProtArmyStray = ImportedFunction("ShuMercsHQProt", "ProtArmyStray");'
        + 'ProtFire = ImportedFunction("ShuMercsHQProt", "ProtFire");'
        + 'ProtTruceSweep = ImportedFunction("ShuMercsHQProt", "ProtTruceSweep");'
        + 'ProtGroupInfo = ImportedFunction("ShuMercsHQProt", "ProtGroupInfo");'
        + 'ProtHullInit = ImportedFunction("ShuMercsHQProt", "ProtHullInit");'
        + 'ProtHullKind = ImportedFunction("ShuMercsHQProt", "ProtHullKind");'
        + 'ProtFrontDist = ImportedFunction("ShuMercsHQProt", "ProtFrontDist");'
        + 'ProtQuestsFail = ImportedFunction("ShuMercsHQProt", "ProtQuestsFail");'
        + 'ProtClanLeave = ImportedFunction("ShuMercsHQProt", "ProtClanLeave");'
        + 'ProtInvestOff = ImportedFunction("ShuMercsHQProt", "ProtInvestOff");'
        + 'ProtProgOff = ImportedFunction("ShuMercsHQProt", "ProtProgOff");'
        + 'ProtRCWinBlock = ImportedFunction("ShuMercsHQProt", "ProtRCWinBlock");'
        + 'ProtPwChance = ImportedFunction("ShuMercsHQProt", "ProtPwChance");'
        + 'ProtCivAway = ImportedFunction("ShuMercsHQProt", "ProtCivAway");'
        + 'ProtCivClear = ImportedFunction("ShuMercsHQProt", "ProtCivClear");'
        + 'ProtCivGuest = ImportedFunction("ShuMercsHQProt", "ProtCivGuest");'
        + 'ProtCivStray = ImportedFunction("ShuMercsHQProt", "ProtCivStray");'
        + 'ProtCivKick = ImportedFunction("ShuMercsHQProt", "ProtCivKick");'
        + 'RenBuyDrop = ImportedFunction("ShuMercsRenDll", "RenBuyDrop");'
        + 'ProtShipStrength = ImportedFunction("ShuMercsHQProt", "ProtShipStrength");'
        + 'ProtStarStrength = ImportedFunction("ShuMercsHQProt", "ProtStarStrength");'
        + 'ProtSpaceWin = ImportedFunction("ShuMercsHQProt", "ProtSpaceWin");'
        + 'ProtDom = ImportedFunction("ShuMercsHQProt", "ProtDom");'
        + 'ProtPwBegin = ImportedFunction("ShuMercsHQProt", "ProtPwBegin");'
        + 'ProtPwAdd = ImportedFunction("ShuMercsHQProt", "ProtPwAdd");'
        + 'ProtPwStar = ImportedFunction("ShuMercsHQProt", "ProtPwStar");'
        + 'ProtPwClear = ImportedFunction("ShuMercsHQProt", "ProtPwClear");'
        + 'ProtPwAddTo = ImportedFunction("ShuMercsHQProt", "ProtPwAddTo");'
        + 'ProtPwUnits = ImportedFunction("ShuMercsHQProt", "ProtPwUnits");'
        + 'ProtPwRatio = ImportedFunction("ShuMercsHQProt", "ProtPwRatio");'
        + 'ProtFleetShopDaily = ImportedFunction("ShuMercsHQProt", "ProtFleetShopDaily");'
        + 'ProtPwInfo = ImportedFunction("ShuMercsHQProt", "ProtPwInfo");'
        + 'ProtFleetInit = ImportedFunction("ShuMercsHQProt", "ProtFleetInit");'
        + 'ProtFleetAdopt = ImportedFunction("ShuMercsHQProt", "ProtFleetAdopt");'
        + 'ProtFleetPick = ImportedFunction("ShuMercsHQProt", "ProtFleetPick");'
        + 'ProtVideo = ImportedFunction("ShuMercsHQProt", "ProtVideo");'
        + 'ProtMercPick = ImportedFunction("ShuMercsHQProt", "ProtMercPick");'
        + 'ProtTerronLock = ImportedFunction("ShuMercsHQProt", "ProtTerronLock");'
        + 'ProtKellerMortal = ImportedFunction("ShuMercsHQProt", "ProtKellerMortal");'
        + 'ProtBigOwn = ImportedFunction("ShuMercsHQProt", "ProtBigOwn");'
        + 'ProtFlagRehomed = ImportedFunction("ShuMercsHQProt", "ProtFlagRehomed");'
        + 'ProtArmyPlan = ImportedFunction("ShuMercsHQProt", "ProtArmyPlan");'
        + 'PlanetFloor = ImportedFunction("ShuMercsRenDll", "RenPlanetFloor");',
        Scope);

    ExpectValue('RankVersion()', 7);
    ExpectValue('FactionVersion()', 4);
    ExpectValue('ClearRank()', 1);
    for I := 0 to 511 do
      ExpectValue('SetRank(' + IntToStr(I) + ', 5)', 1);
    ExpectValue('CountRanks()', 512);
    ExpectValue('SetRank(512, 5)', 0);
    ExpectValue('SetRank(0, 8)', 1);
    ExpectValue('RemoveRank(0)', 1);
    ExpectValue('RemoveRank(0)', 0);
    ExpectValue('SetRank(512, 5)', 1);
    ExpectValue('CountRanks()', 512);
    Check(ProtectorateRankTextKey(512, 'Name') = '', 'Ranks must be inactive before initialization');
    ExpectValue('InitRanks()', 1); // Missing assets must leave normal images available.
    ExpectValue('RankImages()', 0);
    Check(ProtectorateRankTextKey(512, 'Name') = 'RankProtectorate.Advisor.Name', 'Rank name lookup');
    Check(ProtectorateRankTextKey(512, 'Name', True) = 'RankProtectorate.Commander.Name', 'Next rank name lookup');
    ExpectValue('SetRank(512, 100)', 1);
    Check(IsProtectorateHead(512), 'Rank must clamp to Head');
    Check(ProtectorateRankImage(512, 'FormShip2') = '', 'Missing image should leave the usual rank image');
    ExpectValue('ClearRank()', 1);
    ExpectValue('SetRank(512, -4)', 1);
    Check(ProtectorateRankTextKey(512, 'Name') = 'RankProtectorate.Trainee.Name', 'Rank must clamp to Trainee');
    ResetShuMercsNative;
    ExpectValue('CountRanks()', 0);
    AssetDefinitions := TBlockParEC.Create;
    CacheDataRoot := TDataEC.Create;
    Check(InitializePackageCollection, 'Loose package initialization');
    try
      Bitmaps := AssetDefinitions.AddChildBlock('Bm');
      ShipIcons := Bitmaps.AddChildBlock('FormShip2');
      RatingIcons := Bitmaps.AddChildBlock('FormRating2');
      for I := 1 to 9 do
      begin
        // Rank init checks the path and file availability. No graphics are loaded.
        ShipIcons.AddParam('2PtRank' + IntToStr(I), UTF8Decode(ParamStr(0)));
        RatingIcons.AddParam('2PtRank' + IntToStr(I), UTF8Decode(ParamStr(0)));
      end;
      CacheDataRoot.AddMissingFromBlock(AssetDefinitions);
      ExpectValue('InitRanks()', 2);
      ExpectValue('RankImages()', 1);
      ExpectValue('SetRank(512, 8)', 1);
      Check(ProtectorateRankImage(512, 'FormShip2') = 'GI,Bm.FormShip2.2PtRank9', 'Ship rank image');
      Check(ProtectorateRankImage(512, 'FormRating2') = 'GI,Bm.FormRating2.2PtRank9', 'Rating rank image');
    finally
      FreeAndNil(CacheDataRoot);
      AssetDefinitions.Free;
      FinalizePackageCollection;
    end;
    ExpectValue('SetEmblem(Ship, 1)', 1);
    Check(Ship.GetFactionEmblemKey = 'SubFactionPlayerMercsFixedStanding', 'Ship emblem override');
    Check(Ship.GetFactionNameKey <> Ship.GetFactionEmblemKey, 'The logical faction must retain its own key');
    ExpectValue('SetEmblem(Ship, 0)', 1);
    Check(Ship.GetFactionEmblemKey = Ship.GetFactionNameKey, 'Ship emblem restored');

    ExpectValue('WarInit()', -41);
    ExpectValue('WarShow(100, 1)', 0);
    UiStyleConfig := TBlockParEC.Create;
    try
      Definition := UiStyleConfig.AddChildBlock('StarMap').AddChildBlock('Panel').AddChildBlock('Panel');
      Definition.AddChildBlock('ShuMercsHQWarBar').AddChildBlock('Panel').AddChildBlock('StatusBar');
      ExpectValue('WarInit()', 1);
      ExpectValue('WarShow(130, 1)', 1);
      Check(GetProtectorateWarBarProgress = 100, 'War progress caps at 100 percent');
      ExpectValue('WarBar(-2, 1)', 1);
      Check(GetProtectorateWarBarProgress = 0, 'War progress clamps at zero');
      ExpectValue('WarShow(50, 0)', 1);
      Check(GetProtectorateWarBarProgress = -1, 'War progress widget is hidden');
    finally
      FreeAndNil(UiStyleConfig);
    end;

    Star.DaysSincePlayerVisit := 137;
    ExpectValue('StarDays(Star)', 137);
    ExpectValue('StarDays(0)', -1);
    ExpectImportError('Value = StarDays(1);', 'Invalid object handle');
    ExpectImportError('Value = StarDays(Item);', 'Invalid object handle');
    ExpectImportError('Value = StarDays();', 'Wrong argument count');

    Ship.GuaranteedDeathDropItems.Add(Item);
    ExpectValue('DropHas(Ship, Item)', 1);
    ExpectValue('DropHas(Ship, OtherItem)', 0);
    ExpectValue('DropTake(Ship, OtherItem)', 0);
    ExpectValue('DropTake(0, Item)', 0);
    ExpectValue('DropTake(Ship, 0)', 0);
    ExpectValue('DropTake(Ship, Item)', 1);
    Check(IsLiveGameObject(Item), 'RenDropTake freed the item');
    ExpectValue('DropHas(Ship, Item)', 0);
    ExpectValue('DropTake(Ship, Item)', 0);

    Player.Name := 'Test';
    ExpectValue('TypeShow(0, "", "")', 0);
    ExpectValue('TypeShow(1, "Mercenary", "Veteran")', 7);
    Check(Player.GetFullName(' ') = 'Mercenary Test', 'Player full name hook');
    Check(Player.GetCharacterName = 'Veteran', 'Player character hook');
    Check(Player.GetLocalizedTypeName = 'Mercenary', 'Player type hook');
    Check(RenovationPlayerTitle(Ship, False) = '', 'Other ships retain their title');
    ExpectValue('PlanetFloor(0)', 0);
    Planet.CurrentStar := Star;
    Star.Status.CustomFaction := 'TestFaction';
    Check(Planet.RelationToShip(Player) = 0, 'Relation without floor');
    ExpectValue('PlanetFloor(Planet)', 1);
    Check(Planet.RelationToShip(Player) = 30, 'Player gets the floor on the selected planet');
    Check(Planet.RelationToShip(Ship) = 0, 'Planet floor excludes NPCs');
    ExpectValue('LoadReset(0)', 1);
    Check(RenovationPlayerTitle(Player, False) = '', 'Load reset deactivates the title');
    Check(Planet.RelationToShip(Player) = 0, 'Load reset clears the selected planet');
    ExpectValue('PlanetFloor(0)', 1);
    ExpectValue('TypeShow(0, "", "")', 7);

    ExpectValue('StarHostileFaction(Star) == "TestFaction"', 1);
    Check(not RenovationBlocksDocking('MercHQ', Ship), 'HQ guard starts disabled');
    ExpectValue('RenHQGuard(0)', 3);
    Check(RenovationBlocksDocking('MercHQ', Ship), 'No AI landing at mercenary HQ');
    Check(not RenovationBlocksDocking('MercHQ', Player), 'HQ guard excludes player');
    Check(not RenovationBlocksDocking('Other', Ship), 'HQ guard excludes ordinary stations');
    ExpectValue('RenCanDock(0)', -1);
    ExpectImportError('Value = RenCanDock(Item);', 'Invalid object handle');
    ExpectValue('RenKit("Red", "Atlant", "Faey")', 96);
    Check(RenovationOwnership(42) = 'Atlant' + #13#10, 'Organization kit');
    Check(RenovationOwnership(40) = '', 'Ordinary cargo');
    ExpectValue('RenSquad(0,0,"Squad")', 1);
    Ship.PartnerShip := Player;
    ExpectValue('RenSquad(1,Ship,"Squad")', 1);
    Check(RenovationShipLabel(Ship) = 'Squad', 'Partner belongs to the squad');
    Check(RenovationCargoReserve(Ship, 50) = 0, 'Squad reserve');
    ExpectValue('RenSquad(2,Ship,"Squad")', 1);
    Check(RenovationShipLabel(Ship) = '', 'Removed squad member');
    Ship.PartnerShip := nil;
    ExpectValue('RenEmployer(Ship,"Employer")', 1);
    Check(RenovationShipLabel(Ship) = 'Employer', 'Employer label');
    ExpectValue('LoadReset(0)', 1);
    Check(RenovationShipLabel(Ship) = '', 'Employer reset');
    ExpectValue('ProtMapVersion()', 25);
    ExpectValue('ProtExeOk()', -1);
    ExpectValue('ProtKill(0,0,0)', 1);
    ExpectValue('ProtKill(2,Star,0)', 0);
    ExpectImportError('Value = ProtKill(99,0,0);', 'Unsupported ProtKill action');
    ExpectImportError('Value = ProtKill(2,Item,0);', 'Invalid object handle');
    Bounty.TypeName := 'ShuMercs_HeadBountyInfo';
    Bounty.Data[1] := 100;
    Bounty.TextData2 := 'DeadOrAlive';
    Ship.CustomShipInfos := TList.Create;
    try
      Ship.CustomShipInfos.Add(@Bounty);
      ExpectValue('ProtBountyLine("<Bounty>", "<Bounty>/<BountyAlive>", 150)', 1);
      Check(ProtectorateBounty(Ship) = #13#10'100/150', 'Alive bounty multiplier');
      Bounty.TextData2 := '';
      Check(ProtectorateBounty(Ship) = #13#10'100', 'Dead bounty');
    finally
      FreeAndNil(Ship.CustomShipInfos);
    end;
    ExpectValue('ProtRelInit()', 1);
    ExpectValue('ProtRelSet(1, 49)', 1);
    Check(ProtectorateRelation(Ship, Player) = -1, 'Unrelated ships retain ordinary relations');
    ExpectValue('ProtSelfFollow(1)', 1);
    Check(ProtectorateSkipFollow, 'Self follow guard');
    ExpectValue('ProtAltOn(-1)', 0);
    ExpectValue('ProtAltOn(-1)', 1);
    ExpectValue('ProtAltAdd("One, Two,One")', 2);
    ExpectValue('ProtAltOn(1)', 1);
    Check(ProtectorateTextKey('Two') = 'ProtAlt.Two', 'Alternative text');
    Check(ProtectorateTextKey('Other') = 'Other', 'Unrelated text');
    ExpectValue('ProtAltCond("~One",1)', 1);
    Check(ProtectorateTextKey('One') = 'ProtAltOwn.One', 'Conditional text has priority');
    ExpectValue('ProtAltCond("~One",0)', 0);
    ExpectValue('ProtAltOwn(2)', 2);
    Check(ProtectorateTextKey('GovGreetings.1.Text') = 'ProtAlt.OwnGov.2.Text', 'Government greeting');
    ExpectValue('ProtSeriesSet(1,7)', 1);
    Check(ProtectorateSeriesItem(8) and not ProtectorateSeriesItem(7), 'Module indices are one based');
    ExpectValue('ProtSeriesSet(0,-1)', 1);
    Check(not ProtectorateSeriesItem(8), 'Series reset');
    ExpectValue('ProtTerrSet("7,8,7")', 2);
    ExpectValue('ProtTerrHasDll(7)', 1);
    ExpectValue('ProtTerrMode(-1)', 2);
    ExpectValue('ProtTerrHasDll(7)', 0);
    ExpectValue('ProtEconNews(1)', 14);
    ExpectValue('ProtCallBlock(1)', 1);
    ExpectValue('ProtScoreMark(1)', 1);
    Check(ProtectorateBlocksCall('BABB37FE-1007-4A51-A103-DB9EBEAA4C10') and not ProtectorateBlocksCall('Other'), 'Victory messages');
    Check(ProtectorateEconomicNews and ProtectorateScore, 'News and score switches');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQProt", "InvalidCampaignSignature");', 'signature argument count mismatch');
    ExpectImportError('Value = ProtVideo(1);', 'Unimplemented campaign export: ShuMercsHQProt,ProtVideo');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "UnknownFunction");', 'UnknownFunction');
    TestFaction;
    ResetShuMercsNative;
    Check(not OperativeTitles and not ProtectorateSaveBadge and not CoalitionAwardsBlocked(Player), 'Campaign reset');
    Check(RenovationOwnership(42) = '', 'Reset kit labels');
    Check(not ProtectorateEconomicNews and not ProtectorateScore and not ProtectorateSkipFollow, 'Reset galaxy switches');
    Check(not RenovationBlocksDocking('MercHQ', Ship), 'Reset HQ guard');
    Check(ProtectorateTextKey('Two') = 'Two', 'Reset galaxy localization');
    ExpectImportError('Value = ImportedFunction("DifferentMod", "RenStarDays");', 'external DLL execution is disabled');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "InvalidTypeSignature");', 'Native signature type mismatch');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "InvalidCountSignature");', 'Native signature argument count mismatch');
    WriteLn('Native script import tests passed');
  finally
    EncodedPlayer := OriginalEncodedPlayer;
    Player.FreeInstance;
    Planet.FreeInstance;
    Ship.GuaranteedDeathDropItems.Extract(Item);
    Ship.GuaranteedDeathDropItems.Free;
    Ship.FreeInstance;
    OtherItem.Free;
    Item.Free;
    Star.Free;
    FreeAndNil(ScriptLibraryCache);
    FreeAndNil(GameDataConfig);
    Scope.Free;
    FreeAndNil(SharedScriptVariables);
    FinalizeScriptEngine;
  end;
end.
