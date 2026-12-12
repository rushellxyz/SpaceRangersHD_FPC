unit ShuMercsNative;

{$I GameOptions.inc}

interface

function AssignProtectorateRank(ShipId, Rank: Integer): Boolean;
function RenovationOwnership(Flag: Byte): WideString;
function RenovationKitStorage(Flag: Byte; Location: TObject): Boolean;
function RenovationShipLabel(Ship: TObject): WideString;
function RenovationBlocksDocking(const StationType: WideString; Ship: TObject): Boolean;
function RenovationCargoReserve(Ship: TObject; Desired: Integer): Integer;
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
  GR_Main,
  NativeScriptLibrary,
  aGalaxy,
  aItem,
  aPlanet,
  aPlayer,
  aRuins,
  aShip;

const
  RanksLibrary = 'Mods/ShusRangers/RiseOfTheProtectorate/DATA/Script/ShuMercsHQ_Ranks.dll';
  RenovationLibrary = 'Mods/ShusRangers/ShuMercs/DATA/Script/ShuMercs_Renovation.dll';
  RankNames: array[0..8] of WideString = (
    'Trainee', 'Specialist', 'Inspector', 'Contractor', 'Curator', 'Advisor', 'Commander', 'Commissar', 'Head'
  );

var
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

procedure ConfigureRenovation(Enabled: Boolean);
begin
  SetNativeScriptLibraryEnabled(RenovationLibrary, Enabled);
end;

procedure ResetRenovationState;
begin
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
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenKit,str,str,str', @SetKit);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenSquad,int,dword,str', @SetSquad);
  RegisterNativeScriptFunction(RenovationLibrary, 'int,RenEmployer,dword,str', @SetEmployer);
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
