unit ShuMercsNative;

{$I GameOptions.inc}

interface

function AssignProtectorateRank(ShipId, Rank: Integer): Boolean;
function RenovationOwnership(Flag: Byte): WideString;
function RenovationKitStorage(Flag: Byte; Location: TObject): Boolean;
function RenovationShipLabel(Ship: TObject): WideString;
function RenovationBlocksDocking(const StationType: WideString; Ship: TObject): Boolean;
function RenovationCargoReserve(Ship: TObject; Desired: Integer): Integer;
function TakeRenovationDrop(Killer, Victim: TObject): TObject;
function RenovationDisabled(Station: TObject): Boolean;
function RenovationStationAccess(Station, Visitor: TObject): Boolean;
function RenovationStationCaption(Station: TObject): WideString;
procedure RenovationMovement(Ship: TObject);
function RenovationRelocating(Station: TObject): Boolean;
procedure RenovationPlayerDay;
procedure ConfigureRenovation(Enabled: Boolean);
procedure ResetShuMercsNative;
function ProtectorateRankTextKey(ShipId: Cardinal; const Field: WideString; NextRank: Boolean = False): WideString;
function ProtectorateRankImage(ShipId: Cardinal; const Form: WideString): WideString;
function IsProtectorateHead(ShipId: Cardinal): Boolean;
function GetProtectorateWarBarProgress: Integer;
function ProtectorateEmblemKey(Ship: TObject): WideString;
function RenovationPlayerTitle(Ship: TObject; CharacterTitle: Boolean): WideString;
function ApplyRenovationPlanetFloor(Planet, Ship: TObject; Relation: Byte): Byte;

implementation

uses
  ProtectorateNative,
  Math,
  SysUtils,
  EC_Data,
  EC_Expression,
  GameObjectRegistry,
  GameScriptLibrary,
  Globals, GlobalsV, GR_Main,
  NativeScriptLibrary,
  aGalaxy,
  aItem,
  aPlanet,
  aPlayer,
  aRuins,
  aScriptFun,
  aShip;

const
  RanksLibrary = 'Mods/ShusRangers/RiseOfTheProtectorate/DATA/Script/ShuMercsHQ_Ranks.dll';
  RenovationLibrary = 'Mods/ShusRangers/ShuMercs/DATA/Script/ShuMercs_Renovation.dll';
  RankNames: array[0..8] of WideString = (
    'Trainee', 'Specialist', 'Inspector', 'Contractor', 'Curator', 'Advisor', 'Commander', 'Commissar', 'Head'
  );

type
  TBuyDrop = record
    ShipId, ItemId: Cardinal;
    FirstType, LastType, Level: Integer;
  end;

var
  BuyDrops: array[0..7] of TBuyDrop;
  BuyDropCount: Integer;
  StateLock: TRTLCriticalSection;
  Ranks: array[0..511] of record
    ShipId: Integer;
    Rank: Byte;
  end;
  RankCount: Integer;
  RanksInitialized, RankImagesAvailable: Boolean;
  WarBarReady, HQGuardEnabled: Boolean;
  WarBarProgress: LongInt = -1;
  EmblemShip: TShip;
  EmblemShipId: Cardinal;
  PlayerTitleEnabled, PlayerTitleInstalled, PlanetFloorInstalled: Boolean;
  PlayerTypeTitle, PlayerCharacterTitle: WideString;
  KitOwner: array[41..43] of WideString;
  Squad: array[0..15] of record
    Ship: TShip;
    Id: Cardinal;
  end;
  SquadCount: Integer;
  SquadLabel, EmployerLabel: WideString;
  Employer: TShip;
  EmployerId: Cardinal;
  FloorPlanet: TPlanet;
  FloorPlanetId: Cardinal;
  WatchMode, WatchTurn: Integer;
  LastStar, SpyId, RelocationId: Cardinal;
  SpyTarget: TShip;
  SpyInterrupted: Boolean;
  OpenStation, SabotageCount: Integer;
  SabotageDefault: WideString;
  Sabotaged: array[0..31] of record
    Id, UntilTurn: Integer;
    Caption: WideString;
  end;

procedure ConfigureRenovation(Enabled: Boolean);
begin
  SetNativeScriptLibraryEnabled(RenovationLibrary, Enabled);
end;

procedure ResetRenovationState;
begin
  BuyDropCount := 0;
  WatchMode := 0;
  WatchTurn := -1;
  LastStar := 0;
  SpyTarget := nil;
  SpyInterrupted := False;
  RelocationId := 0;
  SabotageCount := 0;
  OpenStation := 0;
  SabotageDefault := '';
  SquadCount := 0;
  SquadLabel := '';
  Employer := nil;
  EmployerLabel := '';
  PlayerTitleEnabled := False;
  FloorPlanet := nil;
  FloorPlanetId := 0;
end;

procedure ResetShuMercsNative;
begin
  EnterCriticalSection(StateLock);
  try
    ResetProtectorate;
    KitOwner[41] := '';
    KitOwner[42] := '';
    KitOwner[43] := '';
    RankCount := 0;
    RanksInitialized := False;
    RankImagesAvailable := False;
    WarBarReady := False;
    HQGuardEnabled := False;
    InterlockedExchange(WarBarProgress, -1);
    EmblemShip := nil;
    EmblemShipId := 0;
    ResetRenovationState;
    PlayerTitleInstalled := False;
    PlanetFloorInstalled := False;
    PlayerTypeTitle := '';
    PlayerCharacterTitle := '';
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function FindRank(ShipId: Integer): Integer;
begin
  for Result := 0 to RankCount - 1 do
    if Ranks[Result].ShipId = ShipId then
      Exit;
  Result := -1;
end;

function AssignedRank(ShipId: Cardinal): Integer;
var
  Index: Integer;
begin
  Result := -1;
  if RanksInitialized then
  begin
    Index := FindRank(Integer(ShipId));
    if Index >= 0 then
      Result := Ranks[Index].Rank;
  end;
end;

function ProtectorateRankTextKey(ShipId: Cardinal; const Field: WideString; NextRank: Boolean): WideString;
var
  Rank: Integer;
begin
  EnterCriticalSection(StateLock);
  try
    Result := '';
    Rank := AssignedRank(ShipId);
    if Rank < 0 then
      Exit;
    if NextRank then
      Rank := Min(Rank, 6) + 1;
    Result := 'RankProtectorate.' + RankNames[Rank] + '.' + Field;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function RankImageKey(const Form: WideString; Rank: Integer): WideString;
begin
  Result := 'Bm.' + Form + '.2PtRank' + IntToStr(Rank + 1);
end;

function ProtectorateRankImage(ShipId: Cardinal; const Form: WideString): WideString;
var
  Rank: Integer;
begin
  EnterCriticalSection(StateLock);
  try
    Result := '';
    if RankImagesAvailable then
    begin
      Rank := AssignedRank(ShipId);
      if Rank >= 0 then
        Result := 'GI,' + RankImageKey(Form, Rank);
    end;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function IsProtectorateHead(ShipId: Cardinal): Boolean;
begin
  EnterCriticalSection(StateLock);
  try
    Result := AssignedRank(ShipId) = 8;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function HaveProtectorateRankImages: Boolean;
var
  Rank: Integer;
begin
  Result := False;
  if CacheDataRoot = nil then
    Exit;
  for Rank := Low(RankNames) to High(RankNames) do
    if not CacheDataRoot.FileExistsByPath(RankImageKey('FormShip2', Rank))
        or not CacheDataRoot.FileExistsByPath(RankImageKey('FormRating2', Rank)) then
      Exit;
  Result := True;
end;

procedure RankInit(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    if not RanksInitialized then
    begin
      RankImagesAvailable := HaveProtectorateRankImages;
      RanksInitialized := True;
    end;
    Args[0].SetInt(1 + Ord(RankImagesAvailable));
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure RankImages(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    Args[0].SetInt(Ord(RankImagesAvailable));
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure WarBarInit(Args: array of TVarEC; Code: TCodeEC);
const
  PanelPath = 'StarMap.Panel.Panel.ShuMercsHQWarBar.Panel';
begin
  WarBarReady := (UiStyleConfig <> nil) and (UiStyleConfig.FindBlockByPath(PanelPath + '.StatusBar') <> nil);
  if WarBarReady then
    Args[0].SetInt(1)
  else
    Args[0].SetInt(-41);
end;

procedure WarBarShow(Args: array of TVarEC; Code: TCodeEC);
var
  Progress: Integer;
begin
  if not WarBarReady then
  begin
    Args[0].SetInt(0);
    Exit;
  end;
  if Args[2].GetInt = 0 then
    Progress := -1
  else
    Progress := EnsureRange(Args[1].GetInt, 0, 100);
  InterlockedExchange(WarBarProgress, Progress);
  Args[0].SetInt(1);
end;

function GetProtectorateWarBarProgress: Integer;
begin
  Result := InterlockedCompareExchange(WarBarProgress, -1, -1);
end;

function AssignProtectorateRank(ShipId, Rank: Integer): Boolean;
var
  Index: Integer;
begin
  EnterCriticalSection(StateLock);
  try
    Index := FindRank(ShipId);
    if Index < 0 then
    begin
      if RankCount = Length(Ranks) then
        Exit(False);
      Index := RankCount;
      Ranks[Index].ShipId := ShipId;
      Inc(RankCount);
    end;
    Ranks[Index].Rank := EnsureRange(Rank, 0, 8);
    Result := True;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure RankSet(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(Ord(AssignProtectorateRank(Args[1].GetInt, Args[2].GetInt)));
end;

procedure RankRemove(Args: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
begin
  EnterCriticalSection(StateLock);
  try
    Index := FindRank(Args[1].GetInt);
    if Index >= 0 then
    begin
      Dec(RankCount);
      Ranks[Index] := Ranks[RankCount];
    end;
    Args[0].SetInt(Ord(Index >= 0));
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure RankClear(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    RankCount := 0;
    Args[0].SetInt(1);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure RankGetCount(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    Args[0].SetInt(RankCount);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure RankGetVersion(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(7);
end;

procedure FactionGetVersion(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(4);
end;

function CheckedObject(Value: PtrUInt; ExpectedClass: TClass): TObject;
begin
  Result := TObject(Value);
  if (Result <> nil) and (not IsLiveGameObject(Result) or not Result.InheritsFrom(ExpectedClass)) then
    raise EScriptImportError.Create('Invalid object handle (expected ' + UnicodeString(ExpectedClass.ClassName) + ')');
end;

procedure SetPlayerEmblem(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    EmblemShip := TShip(CheckedObject(Args[1].GetDword, TShip));
    if (Args[2].GetInt = 0) or (EmblemShip = nil) then
    begin
      EmblemShip := nil;
      EmblemShipId := 0;
    end
    else
      EmblemShipId := EmblemShip.Id;
    Args[0].SetInt(1);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function ProtectorateEmblemKey(Ship: TObject): WideString;
begin
  EnterCriticalSection(StateLock);
  try
    Result := '';
    if (EmblemShip <> nil) and (Ship = EmblemShip) and (TShip(Ship).Id = EmblemShipId) then
      Result := 'SubFactionPlayerMercsFixedStanding';
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure StarDays(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
begin
  Star := TStar(CheckedObject(Args[1].GetDword, TStar));
  if Star = nil then
    Args[0].SetInt(-1)
  else
    Args[0].SetInt(Star.DaysSincePlayerVisit);
end;

function CheckDeathDrop(const Args: array of TVarEC; Extract: Boolean): Integer;
var
  Ship: TShip;
  Item: TItem;
begin
  Result := 0;
  if (Args[1].GetDword = 0) or (Args[2].GetDword = 0) then
    Exit;
  Ship := TShip(CheckedObject(Args[1].GetDword, TShip));
  Item := TItem(CheckedObject(Args[2].GetDword, TItem));
  if Ship.GuaranteedDeathDropItems = nil then
    Exit;
  // The script takes ownership after RenDropTake and may drop or free the item.
  if Extract then
    Result := Ord(Ship.GuaranteedDeathDropItems.Extract(Item) <> nil)
  else
    Result := Ord(Ship.GuaranteedDeathDropItems.IndexOf(Item) >= 0);
end;

procedure DropHas(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(CheckDeathDrop(Args, False));
end;

procedure DropTake(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(CheckDeathDrop(Args, True));
end;

procedure SetKit(Args: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  EnterCriticalSection(StateLock);
  try
    for I := 41 to 43 do
      KitOwner[I] := Copy(Args[I - 40].GetString, 1, 383);
    Args[0].SetInt($60);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function RenovationOwnership(Flag: Byte): WideString;
begin
  Result := '';
  if not (Flag in [41..43]) then
    Exit;
  EnterCriticalSection(StateLock);
  try
    Result := KitOwner[Flag];
    if Result <> '' then
      Result := Result + #13#10;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function RenovationKitStorage(Flag: Byte; Location: TObject): Boolean;
const
  Organizations: array[41..43] of WideString = ('RedAxes', 'Atlant', 'Faeyangelion');
var
  Station: TShip;
begin
  Result := False;
  if not (Flag in [41..43]) or not (Location is TRuins) or (RenovationOwnership(Flag) = '') then
    Exit;
  Station := TShip(Location);
  Result := ((Station.TypeNameOverrideKey = 'MercHQ') or (Station.TypeNameOverrideKey = 'MercHQ_licensed'))
      and (Station.GetFactionNameKey = 'SubFaction' + Organizations[Flag] + 'FixedStanding');
end;

function SquadIndex(Ship: TShip): Integer;
begin
  for Result := 0 to SquadCount - 1 do
    if (Squad[Result].Ship = Ship) and (Squad[Result].Id = Ship.Id) then
      Exit;
  Result := -1;
end;

procedure SetSquad(Args: array of TVarEC; Code: TCodeEC);
var
  Ship: TShip;
  Index: Integer;
begin
  Ship := TShip(CheckedObject(Args[2].GetDword, TShip));
  EnterCriticalSection(StateLock);
  try
    SquadLabel := Args[3].GetString;
    if Args[1].GetInt = 0 then
      SquadCount := 0
    else if Ship <> nil then
    begin
      Index := SquadIndex(Ship);
      if (Args[1].GetInt = 1) and (Index < 0) and (SquadCount < Length(Squad)) then
      begin
        Squad[SquadCount].Ship := Ship;
        Squad[SquadCount].Id := Ship.Id;
        Inc(SquadCount);
      end
      else if (Args[1].GetInt = 2) and (Index >= 0) then
      begin
        Dec(SquadCount);
        Squad[Index] := Squad[SquadCount];
      end;
    end;
    Args[0].SetInt(1);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure SetEmployer(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    Employer := TShip(CheckedObject(Args[1].GetDword, TShip));
    if Employer <> nil then
      EmployerId := Employer.Id;
    EmployerLabel := Args[2].GetString;
    Args[0].SetInt(1);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

// Access the transient squad list under StateLock. Both address and ID must
// still match in case a destroyed ship's address has been reused.
function IsSquadMember(Ship: TShip): Boolean;
begin
  Result := (SquadCount > 0) and (Ship.PartnerShip <> nil) and (Ship.PartnerShip = GetPlayer) and (SquadIndex(Ship) >= 0);
end;

function RenovationShipLabel(Ship: TObject): WideString;
begin
  Result := '';
  EnterCriticalSection(StateLock);
  try
    if (Employer <> nil) and (Ship = Employer) and (TShip(Ship).Id = EmployerId) then
      Result := EmployerLabel
    else if IsSquadMember(TShip(Ship)) then
      Result := SquadLabel;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

const
  SabotageHooks = $200; // station targeting, CanDock and CheckDockingPermission

procedure Sabotage(Args: array of TVarEC; Code: TCodeEC);
var
  StationId, UntilTurn, I: Integer;
begin
  StationId := Args[1].GetInt;
  UntilTurn := Args[2].GetInt;
  Args[0].SetInt(SabotageHooks);
  if StationId = 0 then
  begin
    SabotageCount := 0;
    SabotageDefault := Copy(Args[3].GetString, 1, 255);
    Exit;
  end;
  I := 0;
  while (I < SabotageCount) and (Sabotaged[I].Id <> StationId) do
    Inc(I);
  if UntilTurn <= 0 then
  begin
    if I < SabotageCount then
    begin
      Dec(SabotageCount);
      Sabotaged[I] := Sabotaged[SabotageCount];
    end;
    Exit;
  end;
  if I = Length(Sabotaged) then
    raise EScriptImportError.Create(UnicodeString('RenSab station limit exceeded'));
  if I = SabotageCount then
    Inc(SabotageCount);
  Sabotaged[I].Id := StationId;
  Sabotaged[I].UntilTurn := UntilTurn;
  Sabotaged[I].Caption := Copy(Args[3].GetString, 1, 63);
end;

procedure SabotageOpen(Args: array of TVarEC; Code: TCodeEC);
begin
  OpenStation := Args[1].GetInt;
  Args[0].SetInt(SabotageHooks);
end;

function RenovationStationAccess(Station, Visitor: TObject): Boolean;
begin
  Result := (OpenStation > 0) and (Visitor <> nil) and (Visitor = GetPlayer) and (Station is TRuins)
      and (TRuins(Station).Id = OpenStation) and not TRuins(Station).NoLanding and TRuins(Station).InNormalSpace;
end;

function RenovationDisabled(Station: TObject): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (SabotageCount = 0) or (Galaxy = nil) or not (Station is TRuins) then
    Exit;
  for I := 0 to SabotageCount - 1 do
    if Sabotaged[I].Id = TRuins(Station).Id then
    begin
      if Galaxy.CurrentTurn < Sabotaged[I].UntilTurn then
        Exit(True);
      TRuins(Station).NoLanding := False;
      Dec(SabotageCount);
      Sabotaged[I] := Sabotaged[SabotageCount];
      Exit;
    end;
end;

function RenovationStationCaption(Station: TObject): WideString;
var
  I: Integer;
begin
  Result := '';
  if (SabotageCount = 0) or (Galaxy = nil) or not (Station is TRuins) then
    Exit;
  for I := 0 to SabotageCount - 1 do
    if (Sabotaged[I].Id = TRuins(Station).Id) and (Galaxy.CurrentTurn < Sabotaged[I].UntilTurn) then
    begin
      Result := Sabotaged[I].Caption;
      if Result = '' then
        Result := SabotageDefault;
      Exit;
    end;
end;

procedure Watch(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
begin
  Star := TStar(CheckedObject(Args[2].GetDword, TStar));
  WatchMode := Args[1].GetInt and 3;
  if Star <> nil then
    LastStar := Star.Id;
  Args[0].SetInt(1);
end;

// The Windows rank line routes action 54 to g_RenArrive and 55 to
// g_RenTick. Dispatch only to ShuMercs to avoid unrelated mod actions.
procedure RunWatchEvent(const Name: WideString; Star: TStar);
var
  Args: array of TVarEC;
  I: Integer;
begin
  SetLength(Args, 3 + Ord(Star <> nil));
  try
    for I := 0 to High(Args) do
      Args[I] := TVarEC.Create(vkEmpty);
    Args[1].SetString('Mod_ShuMercs');
    Args[2].SetString(Name);
    if Star <> nil then
      Args[3].SetDword(PtrUInt(Star));
    SF_RunFunctionFromScript(Args, nil);
  finally
    for I := 0 to High(Args) do
      Args[I].Free;
  end;
end;

procedure RenovationPlayerDay;
var
  Star: TStar;
begin
  if (WatchMode = 0) or (GetPlayer = nil) or (Galaxy = nil) or (Galaxy.CurrentTurn = WatchTurn) then
    Exit;
  WatchTurn := Galaxy.CurrentTurn;
  Star := GetPlayer.CurrentStar;
  if ((WatchMode and 1) <> 0) and (Star <> nil) and not GetPlayer.InHyperspace and (LastStar <> Star.Id) then
  begin
    LastStar := Star.Id;
    RunWatchEvent('RenArrive', Star);
  end;
  if (WatchMode and 2) <> 0 then
    RunWatchEvent('RenTick', nil);
end;

function RenovationRelocating(Station: TObject): Boolean;
begin
  Result := (RelocationId <> 0) and (Station is TRuins) and (TRuins(Station).Id = RelocationId);
end;

procedure Relocate(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(0);
  case Args[1].GetInt of
    1:
    begin
      RelocationId := Args[2].GetInt;
      Args[0].SetInt(1);
    end;
    2:
      if (GetPlayer <> nil) and RenovationRelocating(GetPlayer.DockedTo) and (CurrentScreenId = screenRuinsTalk)
          and (RuinsTalkScreen <> nil) then
      begin
        RuinsTalkScreen.DepartWithStation(2);
        Args[0].SetInt(1);
      end;
  end;
end;

// The mod explicitly assigns a ship pointer to an int before invoking
// RenSpy. Resolve that value only against ships owned by the current
// galaxy. Never dereference a truncated address or guess between matches.
function SpyShip(Token: Cardinal): TShip;
var
  I, J: Integer;
  Star: TStar;

  procedure Consider(Ship: TShip);
  begin
    if (Ship = nil) or (Cardinal(PtrUInt(Ship)) <> Token) then
      Exit;
    if (Result <> nil) and (Result <> Ship) then
      raise EScriptImportError.Create(UnicodeString('Ambiguous ship token in RenSpy'));
    Result := Ship;
  end;

begin
  Result := nil;
  if Token = 0 then
    Exit;
  if Galaxy <> nil then
  begin
    for I := 0 to Galaxy.Stars.Count - 1 do
    begin
      Star := Galaxy.Stars[I];
      for J := 0 to Star.Ships.Count - 1 do
        Consider(Star.Ships[J]);
    end;
    if Galaxy.ShipsInTransit <> nil then
      for I := 0 to Galaxy.ShipsInTransit.Count - 1 do
        Consider(Galaxy.ShipsInTransit[I]);
  end;
  if Result = nil then
    raise EScriptImportError.Create(UnicodeString('Unknown ship token in RenSpy'));
end;

procedure Spy(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt = 1 then
  begin
    SpyTarget := SpyShip(Cardinal(Args[2].GetInt));
    if SpyTarget <> nil then
      SpyId := SpyTarget.Id;
    SpyInterrupted := False;
  end;
  Args[0].SetInt(Ord(not SpyInterrupted));
  if Args[1].GetInt = 2 then
    SpyInterrupted := False;
end;

procedure RenovationMovement(Ship: TObject);
var
  Player: TPlayer;
begin
  if (SpyTarget = nil) or (Ship <> SpyTarget) or SpyInterrupted or (SpyTarget.Id <> SpyId) then
    Exit;
  Player := GetPlayer;
  SpyInterrupted := (Player = nil) or (Player.CurrentStar <> SpyTarget.CurrentStar)
      or Player.InHyperspace or SpyTarget.InHyperspace
      or (Sqr(Player.Position.X - SpyTarget.Position.X) + Sqr(Player.Position.Y - SpyTarget.Position.Y) > 40000);
end;

procedure HQGuard(Args: array of TVarEC; Code: TCodeEC);
begin
  // These rules stay installed across RenLoadReset, until galaxy teardown.
  HQGuardEnabled := True;
  Args[0].SetInt(3);
end;

function RenovationBlocksDocking(const StationType: WideString; Ship: TObject): Boolean;
begin
  Result := HQGuardEnabled and (Ship <> GetPlayer) and ((StationType = 'MercHQ') or (StationType = 'MercHQ_licensed'));
end;

procedure CanDock(Args: array of TVarEC; Code: TCodeEC);
var
  Station: TRuins;
begin
  Station := TRuins(CheckedObject(Args[1].GetDword, TRuins));
  if (Station = nil) or (GetPlayer = nil) then
    Args[0].SetInt(-1)
  else
    Args[0].SetInt(Ord(Station.CanDock(GetPlayer)));
end;

function RenovationCargoReserve(Ship: TObject; Desired: Integer): Integer;
var
  Ranger: TShip;
  Remaining, I: Integer;
  HasKit: Boolean;

  procedure CountItem(Item: TItem);
  begin
    // RenKitCode is 40 + organization number. Other protected cargo alone
    // must not change an ordinary ranger's trade and landing decisions.
    if Item.NoDropFlag in [41..43] then
      HasKit := True;
    if (Item.NoDropFlag <> 0) or (Item.ScriptItem <> nil) or ((Item is TEquipment) and (TEquipment(Item).EquippedFlag <> 0)) then
      Dec(Remaining, Item.Weight);
  end;

begin
  Result := Desired;
  if (Desired <= 0) or (Ship = GetPlayer) then
    Exit;
  Ranger := TShip(Ship);
  EnterCriticalSection(StateLock);
  try
    if IsSquadMember(Ranger) then
      Exit(0);
    if not HQGuardEnabled then
      Exit;
  finally
    LeaveCriticalSection(StateLock);
  end;
  if Ranger.GetHull = nil then
    Exit;
  HasKit := False;
  Remaining := Ranger.GetHull.Weight;
  for I := 1 to Ranger.Inventory.Count - 1 do
    CountItem(Ranger.Inventory[I]);
  for I := 0 to Ranger.Artefacts.Count - 1 do
    CountItem(Ranger.Artefacts[I]);
  if HasKit then
    Result := EnsureRange(Remaining, 0, Desired);
end;

procedure BuyDrop(Args: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
  Id: Cardinal;
begin
  Id := Cardinal(Args[1].GetInt);
  EnterCriticalSection(StateLock);
  try
    if Id = 0 then
      BuyDropCount := 0
    else
    begin
      Index := 0;
      while (Index < BuyDropCount) and (BuyDrops[Index].ShipId <> Id) do
        Inc(Index);
      if Index < Length(BuyDrops) then
      begin
        if Index = BuyDropCount then
          Inc(BuyDropCount);
        BuyDrops[Index].ShipId := Id;
        BuyDrops[Index].ItemId := Cardinal(Args[2].GetInt);
        BuyDrops[Index].FirstType := Args[3].GetInt;
        BuyDrops[Index].LastType := Args[4].GetInt;
        BuyDrops[Index].Level := Args[5].GetInt;
      end;
    end;
    Args[0].SetInt(BuyDropCount);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function TakeRenovationDrop(Killer, Victim: TObject): TObject;
var
  Index: Integer;
  Request: TBuyDrop;
  Ship: TShip;
  Item: TItem;
begin
  Result := nil;
  if (Killer = nil) or (Killer <> GetPlayer) or (Victim = nil) then
    Exit;
  Ship := TShip(Victim);
  EnterCriticalSection(StateLock);
  try
    Index := 0;
    while (Index < BuyDropCount) and (BuyDrops[Index].ShipId <> Ship.Id) do
      Inc(Index);
    if Index = BuyDropCount then
      Exit;
    Request := BuyDrops[Index];
    Dec(BuyDropCount);
    BuyDrops[Index] := BuyDrops[BuyDropCount];
  finally
    LeaveCriticalSection(StateLock);
  end;
  if (Ship.Inventory = nil) or (Ship.Inventory.Count > 512) then
    Exit;
  // A named specimen takes priority even if an earlier item meets the fallback criteria.
  if Request.ItemId <> 0 then
    for Index := 0 to Ship.Inventory.Count - 1 do
    begin
      Item := Ship.Inventory[Index];
      if (Item <> nil) and (Item.Id = Request.ItemId) then
        Exit(Item);
    end;
  for Index := 0 to Ship.Inventory.Count - 1 do
  begin
    Item := Ship.Inventory[Index];
    if (Item is TEquipment) and (Ord(Item.ItemType) >= Request.FirstType) and (Ord(Item.ItemType) <= Request.LastType)
        and (Item.ScriptItem = nil) and (Item.NoDropFlag = 0) and (TEquipment(Item).GetLevel >= Request.Level) then
      Exit(Item);
  end;
end;

procedure LoadReset(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    // The original reset disables session effects while retaining installed hooks.
    // Additional features should reset their transient state here as they are ported.
    ResetRenovationState;
    Args[0].SetInt(1);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure ShowPlayerTitle(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    PlayerTitleEnabled := (Args[1].GetInt > 0) and (Args[2].GetString <> '');
    if PlayerTitleEnabled then
    begin
      PlayerTypeTitle := Args[2].GetString;
      if Args[3].GetString <> '' then
        PlayerCharacterTitle := Args[3].GetString;
      PlayerTitleInstalled := True;
    end;
    // The host has all three presentation paths that the original export hooks.
    Args[0].SetInt(7 * Ord(PlayerTitleInstalled));
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function RenovationPlayerTitle(Ship: TObject; CharacterTitle: Boolean): WideString;
begin
  EnterCriticalSection(StateLock);
  try
    Result := '';
    if PlayerTitleEnabled and (Ship <> nil) and (Ship = GetPlayer) then
    begin
      if CharacterTitle then
        Result := PlayerCharacterTitle
      else
        Result := PlayerTypeTitle;
    end;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure SetPlanetFloor(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    FloorPlanet := TPlanet(CheckedObject(Args[1].GetDword, TPlanet));
    if FloorPlanet <> nil then
    begin
      FloorPlanetId := FloorPlanet.Id;
      PlanetFloorInstalled := True;
    end
    else
      FloorPlanetId := 0;
    Args[0].SetInt(Ord(PlanetFloorInstalled));
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function ApplyRenovationPlanetFloor(Planet, Ship: TObject; Relation: Byte): Byte;
begin
  EnterCriticalSection(StateLock);
  try
    Result := Relation;
    if (Relation < 30) and (FloorPlanet <> nil) and (Planet = FloorPlanet)
        and (TPlanet(Planet).Id = FloorPlanetId) and (Ship <> nil) and (Ship = GetPlayer) then
      Result := 30;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

initialization
  InitCriticalSection(StateLock);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksInit', @RankInit);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksImages', @RankImages);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtWarBarInit', @WarBarInit);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtWarBarShow,int,int', @WarBarShow);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtWarBar,int,int', @WarBarShow);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtPlayerEmblem,dword,int', @SetPlayerEmblem);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksSet,int,int', @RankSet);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksRemove,int', @RankRemove);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksClear', @RankClear);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksCount', @RankGetCount);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtRanksVersion', @RankGetVersion);
  RegisterNativeScriptFunction(RanksLibrary, 'int,ProtFactionVersion', @FactionGetVersion);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenBuyDrop,int,int,int,int,int', @BuyDrop);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenKit,str,str,str', @SetKit);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSquad,int,dword,str', @SetSquad);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenEmployer,dword,str', @SetEmployer);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSab,int,int,str', @Sabotage);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSabOpen,int', @SabotageOpen);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenWatch,int,dword', @Watch);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSpy,int,int', @Spy);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenReloc,int,int', @Relocate);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenHQGuard,int', @HQGuard);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenCanDock,dword', @CanDock);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenStarDays,dword', @StarDays);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenDropHas,dword,dword', @DropHas);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenDropTake,dword,dword', @DropTake);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenLoadReset,int', @LoadReset);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenTypeShow,int,str,str', @ShowPlayerTitle);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenPlanetFloor,dword', @SetPlanetFloor);
finalization
  DoneCriticalSection(StateLock);
end.
