unit ProtectorateNative;

{$I GameOptions.inc}

interface

uses
  EC_Struct;

procedure MarkProtectorateLoot(Source: TObject; Id: Cardinal; var Origin, Destination: TPointF);
function ProtectorateContainer(Id: Cardinal; const Position: TPointF; Weight: Integer): WideString;

function ProtectorateScienceWindow(Station: TObject): Boolean;
function TerritoryCount: Integer;
function TerritoryContains(Id: Cardinal): Boolean;
function ProtectorateMapColor(Star: TObject): WideString;
function ProtectorateTypeKey(Id: Cardinal): WideString;
procedure ConfigureProtectorate(Enabled: Boolean);
function LostPirateContest(System: TObject): Boolean;
function ProtectorateHullSeries: Integer;
procedure RecordProtectorateHit(Ship: TObject);
procedure ProtectorateLiberation(System: TObject);
procedure ProtectorateRecordKill(Killer, Victim: TObject);
function ProtectorateBlocksCall(const Key: WideString): Boolean;
function ProtectorateEconomicNews: Boolean;
function ProtectorateScore: Boolean;
procedure ProtectorateDocked(Ship: TObject);
procedure ResetProtectorate;
function ConsumeKellerProtection(IsKeller: Boolean): Boolean;
function ProtectorateBounty(Ship: TObject): WideString;
function ProtectorateSeriesItem(ModuleIndex: Integer): Boolean;
function ProtectorateMercenaryKill(Ship: TObject): Boolean;
function ProtectorateSkipFollow: Boolean;
function ProtectorateRelation(First, Second: TObject): Integer;
function ProtectorateTextKey(const Key: WideString): WideString;

implementation

uses
  Classes, SysUtils, Math, ProtectorateArmy, ProtectorateCampaign, ProtectorateFaction, ProtectorateOffensive,
  EC_Expression, EC_Str,
  GameScriptLibrary, NativeScriptLibrary, GameObjectRegistry,
  GR_Main, aConst, aTranclucator, aGalaxy, aPlanet, aNormalShip, aGalaxyStruct, aShip, aPlayer, aScript, aScriptFun;

const
  LibraryPath = 'Mods/ShusRangers/RiseOfTheProtectorate/DATA/Script/ShuMercsHQ_Prot.dll';
  RanksPath = 'Mods/ShusRangers/RiseOfTheProtectorate/DATA/Script/ShuMercsHQ_Ranks.dll';

var
  StateLock: TRTLCriticalSection;
  HullActive, ScienceWindow, KellerMortalArmed: Boolean;
  SelectedHull: Integer;
  FireGalaxy: TGalaxy;
  FireActive: Boolean;
  HitIds: array[1..32] of Cardinal;
  HitCount: Integer;
  BattleCount, DecisionCount, ResetCount, AttackCount: Integer;
  Decisions: array[0..7] of record
    StarId: Cardinal;
    Turn, Winner: Integer;
  end;
  ResetStars: array[0..3] of record
    StarId: Cardinal;
    Turn: Integer;
  end;
  Battles: array[0..31] of record
    StarId: Cardinal;
    Turn: Integer;
    Kills: array[TStarFaction, 0..2] of Word;
  end;
  BountyDead, BountyAlive: WideString;
  AlivePercent: Integer;
  Series: array[1..7] of Integer;
  SkipFollow, MercKills, RelationReady, RelationsEnabled: Boolean;
  FreeRelation: Integer;
  AltKeys, ConditionalKeys: TStringList;
  AltQueried, AltEnabled: Boolean;
  OwnGreeting, TerritoryMode: Integer;
  Territory: TStringList;
  BadgeModule, GhostRepairs: Integer;
  DropBoxes, MapActive, TypeActive, StationPeace: Boolean;
  MapKey: WideString;
  TypeCount, KillConstellation: Integer;
  TypesById: array[0..63] of record
    Id: Cardinal;
    Kind: Integer;
  end;
  BlockCalls, EconomicNews, PeaceWithClan, MarkScore, CatchAtHQ: Boolean;

procedure ConfigureProtectorate(Enabled: Boolean);
begin
  SetNativeScriptLibraryEnabled(LibraryPath, Enabled);
  SetNativeScriptLibraryEnabled(RanksPath, Enabled);
end;

procedure ResetProtectorate;
begin
  EnterCriticalSection(StateLock);
  try
    ResetFaction;
    ResetOffensives;
    ResetArmy;
    ResetCampaign;
    KellerMortalArmed := False;
    ScienceWindow := False;
    HullActive := False;
    SelectedHull := 0;
    FireGalaxy := nil;
    FireActive := False;
    HitCount := 0;
    BadgeModule := -1;
    DropBoxes := False;
    MapActive := False;
    MapKey := '';
    TypeActive := False;
    TypeCount := 0;
    StationPeace := False;
    AttackCount := 0;
    KillConstellation := 0;
    GhostRepairs := 0;
    BountyDead := '';
    BountyAlive := '';
    AlivePercent := 150;
    FillChar(Series, SizeOf(Series), $FF);
    SkipFollow := False;
    MercKills := False;
    RelationReady := False;
    RelationsEnabled := False;
    FreeRelation := 50;
    AltQueried := False;
    AltEnabled := False;
    OwnGreeting := 0;
    BattleCount := 0;
    DecisionCount := 0;
    ResetCount := 0;
    Territory.Clear;
    TerritoryMode := 0;
    BlockCalls := False;
    EconomicNews := False;
    PeaceWithClan := False;
    MarkScore := False;
    CatchAtHQ := False;
    AltKeys.Clear;
    ConditionalKeys.Clear;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure BountyLine(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    BountyDead := Copy(Args[1].GetString, 1, 255);
    BountyAlive := Copy(Args[2].GetString, 1, 255);
    if (Args[3].GetInt >= 1) and (Args[3].GetInt <= 1000) then
      AlivePercent := Args[3].GetInt;
    Args[0].SetInt(Ord(BountyDead <> ''));
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function ProtectorateBounty(Ship: TObject): WideString;
var
  I: Integer;
  Info: PCustomShipInfo;
begin
  Result := '';
  if TShip(Ship).CustomShipInfos = nil then
    Exit;
  for I := 0 to TShip(Ship).CustomShipInfos.Count - 1 do
  begin
    Info := TShip(Ship).CustomShipInfos[I];
    if Info.DeleteQueued or (Info.TypeName <> 'ShuMercs_HeadBountyInfo') or (Info.Data[1] <= 0) then
      Continue;
    EnterCriticalSection(StateLock);
    try
      if BountyDead = '' then
        Exit;
      Result := #13#10;
      if (Info.TextData2 = 'DeadOrAlive') and (BountyAlive <> '') then
        Result := Result + ReplaceAllWideString(BountyAlive, '<BountyAlive>', IntToStr(Int64(Info.Data[1]) * AlivePercent div 100))
      else
        Result := Result + BountyDead;
      Result := ReplaceAllWideString(Result, '<Bounty>', IntToStr(Info.Data[1]));
      Exit;
    finally
      LeaveCriticalSection(StateLock);
    end;
  end;
end;

procedure SeriesSet(Args: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
begin
  Index := Args[1].GetInt;
  EnterCriticalSection(StateLock);
  try
    if Index = 0 then
      FillChar(Series, SizeOf(Series), $FF)
    else if Index in [1..7] then
      Series[Index] := Max(-1, Args[2].GetInt);
    Args[0].SetInt(1);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function ProtectorateSeriesItem(ModuleIndex: Integer): Boolean;
var
  Index: Integer;
begin
  Result := False;
  if ModuleIndex <= 0 then
    Exit;
  EnterCriticalSection(StateLock);
  try
    if BadgeModule = ModuleIndex - 1 then
      Exit(True);
    for Index := Low(Series) to High(Series) do
      if Series[Index] = ModuleIndex - 1 then
        Exit(True);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure SelfFollow(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt >= 0 then
    SkipFollow := Args[1].GetInt <> 0;
  Args[0].SetInt(1);
end;

function ProtectorateSkipFollow: Boolean;
begin
  Result := SkipFollow;
end;

procedure MercKill(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt >= 0 then
    MercKills := Args[1].GetInt <> 0;
  Args[0].SetInt(3);
end;

type
  TFaction = (Other, Protectorate, Organization, Freelancer);

function Faction(Ship: TShip): TFaction;
var
  Name: WideString;
begin
  Result := Other;
  if Ship.ScriptShip = nil then
    Exit;
  Name := TScriptShip(Ship.ScriptShip).StateText;
  if ProtectorateName(Name) then
    Result := Protectorate
  else if (Pos('SubFactionRedAxes', Name) = 1) or (Pos('SubFactionAtlant', Name) = 1)
      or (Pos('SubFactionFaeyangelion', Name) = 1) then
    Result := Organization
  else if Pos('SubFactionFreelancers', Name) = 1 then
    Result := Freelancer;
end;

procedure RecordProtectorateHit(Ship: TObject);
var
  S: TShip;
  I: Integer;
begin
  if not FireActive or not ProtectorateShip(Ship) then
    Exit;
  S := TShip(Ship);
  if Pos('PlayerMerc', S.TypeNameOverrideKey) = 1 then
    TScriptShip(S.ScriptShip).Hit := False;
  for I := 1 to HitCount do
    if HitIds[I] = S.Id then
      Exit;
  if HitCount < High(HitIds) then
  begin
    Inc(HitCount);
    HitIds[HitCount] := S.Id;
  end;
end;

procedure Fire(Args: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
begin
  Index := Args[1].GetInt;
  case Index of
    -2:
    begin
      HitCount := 0;
      Args[0].SetInt(0);
    end;
    -1:
    begin
      FireActive := True;
      Args[0].SetInt(2); // weapon and explosion hits
    end;
    0:
      if FireGalaxy <> Galaxy then
      begin
        FireGalaxy := Galaxy;
        HitCount := 0;
        Args[0].SetInt(-1); // let the script scan hit flags saved in this galaxy
      end
      else
        Args[0].SetInt(HitCount);
  else
    if (Index > 0) and (Index <= HitCount) then
      Args[0].SetInt(HitIds[Index])
    else
      Args[0].SetInt(0);
  end;
end;

function HullIndex(Kind: Integer): Integer;
var
  I: Integer;
  Name: WideString;
begin
  Result := -1;
  if not HullActive or not (Kind in [1..7]) then
    Exit;
  Name := 'ProtHull900' + IntToStr(Kind);
  for I := 0 to High(HullSeriesDefinitions) do
    if HullSeriesDefinitions[I].SystemName = Name then
      Exit(I);
end;

function ProtectorateHullSeries: Integer;
begin
  Result := -2; // use the ordinary series selector
  if HullActive and (SelectedHull <> 0) then
    Result := HullIndex(SelectedHull);
end;

procedure HullInit(Args: array of TVarEC; Code: TCodeEC);
begin
  HullActive := True;
  Args[0].SetInt(1); // TShip.SelectRandomHullSeries
end;

procedure HullKind(Args: array of TVarEC; Code: TCodeEC);
var
  Kind: Integer;
begin
  Kind := Args[1].GetInt;
  if Kind in [101..107] then
    Args[0].SetInt(HullIndex(Kind - 100))
  else
  begin
    if not (Kind in [1..7]) then
      Kind := 0;
    SelectedHull := Kind;
    Args[0].SetInt(Kind);
  end;
end;

procedure OwnBadge(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt >= 0 then
    BadgeModule := Args[1].GetInt;
  Args[0].SetInt(1); // TItem.GetOwnerConfigName
end;

procedure DropBoxOn(Args: array of TVarEC; Code: TCodeEC);
begin
  DropBoxes := True;
  Args[0].SetInt(3); // graph lookup and QueueMovingItemDrop
end;

// The DLL stores a two-byte item signature in the fractional coordinates.
// Keep both endpoints marked so existing saves need no extra fields.
procedure LootSignature(Id: Cardinal; out X, Y: Byte);
var
  Hash: QWord;
begin
  Hash := QWord(Id) * $9E3779B1;
  X := (Hash shr 16) and $FF;
  Y := (Hash shr 24) and $FF;
  if X = 0 then
    X := $5A;
  if Y = 0 then
    Y := $A5;
end;

procedure MarkProtectorateLoot(Source: TObject; Id: Cardinal; var Origin, Destination: TPointF);
var
  X, Y: Byte;
  Ship: TShip;

  procedure Mark(var Point: TPointF);
  begin
    Point.X := ((Round(Point.X * 256) and not Int64(255)) or X) / 256;
    Point.Y := ((Round(Point.Y * 256) and not Int64(255)) or Y) / 256;
  end;

begin
  if not DropBoxes or (TerritoryMode = 0) or not (Source is TShip) then
    Exit;
  Ship := TShip(Source);
  if (Ship <> GetPlayer) and (Faction(Ship) <> Protectorate)
      and not ((Ship.TypeId = stRanger) and (Ship.TypeNameOverrideKey = 'ProtOperative'))
      and not ((Ship.TypeId = stTransport) and (Ship.ScriptShip <> nil)
          and ((Ship.TypeNameOverrideKey = 'ProtFleetE') or (Ship.TypeNameOverrideKey = 'ProtFleetL')
              or (Ship.TypeNameOverrideKey = 'ProtFleetT'))) then
    Exit;
  if (Abs(Origin.X) >= 8191) or (Abs(Origin.Y) >= 8191) or (Abs(Destination.X) >= 8191) or (Abs(Destination.Y) >= 8191) then
    Exit;
  LootSignature(Id, X, Y);
  Mark(Origin);
  Mark(Destination);
end;

function ProtectorateContainer(Id: Cardinal; const Position: TPointF; Weight: Integer): WideString;
var
  X, Y: Byte;
begin
  Result := '';
  if not DropBoxes or (Abs(Position.X) >= 8191) or (Abs(Position.Y) >= 8191) then
    Exit;
  LootSignature(Id, X, Y);
  if ((Round(Position.X * 256) and 255) = X) and ((Round(Position.Y * 256) and 255) = Y) then
    Result := 'Protectorate' + IntToStr(Ord(Weight >= 30) + Ord(Weight >= 60) + Ord(Weight >= 100));
end;

procedure GhostFix(Args: array of TVarEC; Code: TCodeEC);
var
  I, J: Integer;
  Planet: TPlanet;
  Ship: TShip;
begin
  if Args[1].GetInt = 1 then
  begin
    GhostRepairs := 0;
    if Galaxy <> nil then
      for I := 0 to Galaxy.Planets.Count - 1 do
      begin
        Planet := Galaxy.Planets[I];
        if (Planet.Warriors = nil) or (Planet.CurrentStar = nil) then
          Continue;
        for J := 0 to Planet.Warriors.Count - 1 do
        begin
          Ship := Planet.Warriors[J];
          if (Ship <> nil) and (Ship.HomePlanet = Planet) and RestoreHomeWarrior(Ship) then
            Inc(GhostRepairs);
        end;
      end;
  end;
  Args[0].SetInt(GhostRepairs);
end;

function ProtectorateMercenaryKill(Ship: TObject): Boolean;
begin
  Result := MercKills and (Faction(TShip(Ship)) in [Organization, Freelancer]);
end;

procedure RelInit(Args: array of TVarEC; Code: TCodeEC);
begin
  RelationReady := True;
  Args[0].SetInt(1);
end;

procedure RelSet(Args: array of TVarEC; Code: TCodeEC);
begin
  RelationsEnabled := RelationReady and (Args[1].GetInt <> 0);
  if (Args[2].GetInt >= 0) and (Args[2].GetInt <= 100) then
    FreeRelation := Args[2].GetInt;
  Args[0].SetInt(Ord(RelationReady));
end;

function ProtectorateRelation(First, Second: TObject): Integer;
var
  A, B, Merc, Fleet: TShip;
  FA, FB: TFaction;
  Escort: Boolean;
begin
  Result := -1;
  if not RelationsEnabled then
    Exit;
  A := TShip(First);
  B := TShip(Second);
  FA := Faction(A);
  FB := Faction(B);
  if PeaceWithClan and (TerritoryMode > 0) and (((FA = Protectorate) and (B.OwnerId = oiPirate))
      or ((FB = Protectorate) and (A.OwnerId = oiPirate))) then
    Exit(50);
  if (FA = Protectorate) and (FB in [Organization, Freelancer]) then
  begin
    Fleet := A;
    Merc := B;
  end
  else if (FB = Protectorate) and (FA in [Organization, Freelancer]) then
  begin
    Fleet := B;
    Merc := A;
  end
  else
    Exit;
  if (A.EnemyShip = B) or (B.EnemyShip = A) then
    Exit(0);
  Escort := (Fleet.TypeNameOverrideKey = 'ProtFleetE') or (Fleet.TypeNameOverrideKey = 'ProtFleetL')
      or (Fleet.TypeNameOverrideKey = 'ProtFleetT');
  if (FA = Freelancer) or (FB = Freelancer) then
  begin
    if Escort then
      Exit(100);
    Exit(FreeRelation);
  end;
  if (GetPlayer = nil) or (A = GetPlayer) or (B = GetPlayer) then
    Exit;
  Result := Merc.RelationToShip(GetPlayer);
  if Escort and (Result >= 10) then
    Result := 100;
end;

procedure ExeOk(Args: array of TVarEC; Code: TCodeEC);
begin
  // The PE compatibility probe returns -1 when there is no PE image.
  Args[0].SetInt(-1);
end;

procedure SetKeys(const Keys: WideString; Conditional, Enabled: Boolean);
var
  Key: WideString;
  Name: String;
  I, Index: Integer;
begin
  for I := 0 to CountDelimitedPartsW(Keys, ',') - 1 do
  begin
    Key := Trim(ExtractDelimitedPartW(Keys, I, ','));
    if Key = '' then
      Continue;
    Name := UTF8Encode(Key);
    if Conditional then
    begin
      Index := ConditionalKeys.IndexOf(Name);
      if Enabled and (Index < 0) then
        ConditionalKeys.Add(Name)
      else if not Enabled and (Index >= 0) then
        ConditionalKeys.Delete(Index);
    end
    else if AltKeys.Count < 512 then
      AltKeys.Add(Name);
  end;
end;

procedure AltAdd(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    SetKeys(Args[1].GetString, False, True);
    Args[0].SetInt(AltKeys.Count);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure AltCond(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    SetKeys(Args[1].GetString, True, Args[2].GetInt > 0);
    Args[0].SetInt(ConditionalKeys.Count);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure AltOn(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    if Args[1].GetInt = -1 then
    begin
      Args[0].SetInt(Ord(AltQueried));
      AltQueried := True;
    end
    else
    begin
      AltEnabled := (Args[1].GetInt > 0) and (AltKeys.Count > 0);
      Args[0].SetInt(Ord(AltEnabled));
    end;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure AltOwn(Args: array of TVarEC; Code: TCodeEC);
begin
  EnterCriticalSection(StateLock);
  try
    OwnGreeting := Args[1].GetInt;
    if (OwnGreeting < 0) or (OwnGreeting > 10) then
      OwnGreeting := 0;
    Args[0].SetInt(OwnGreeting);
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

function ProtectorateTextKey(const Key: WideString): WideString;
var
  Name: String;
begin
  Result := Key;
  EnterCriticalSection(StateLock);
  try
    if not AltEnabled and (ConditionalKeys.Count = 0) and (OwnGreeting = 0) then
      Exit;
    Name := UTF8Encode(Key);
    if (OwnGreeting > 0) and (Pos('GovGreetings.', Key) = 1) and (Copy(Key, Length(Key) - 4, 5) = '.Text') then
      Result := 'ProtAlt.OwnGov.' + IntToStr(OwnGreeting) + '.Text'
    else if ConditionalKeys.IndexOf('~' + Name) >= 0 then
      Result := 'ProtAltOwn.' + Key
    else if (ConditionalKeys.IndexOf(Name) >= 0) or (AltEnabled and (AltKeys.IndexOf(Name) >= 0)) then
      Result := 'ProtAlt.' + Key;
  finally
    LeaveCriticalSection(StateLock);
  end;
end;

procedure CallBlock(Args: array of TVarEC; Code: TCodeEC);
begin
  BlockCalls := Args[1].GetInt <> 0;
  Args[0].SetInt(1);
end;

function ProtectorateBlocksCall(const Key: WideString): Boolean;
begin
  Result := BlockCalls and ((Key = 'BABB37FE-1007-4A51-A103-DB9EBEAA4C10') or (Key = 'F58A7397-0157-4296-B8D8-6CC70DA1B37C'));
end;

procedure EconNews(Args: array of TVarEC; Code: TCodeEC);
begin
  EconomicNews := Args[1].GetInt <> 0;
  // All fourteen checks in TPlanet.TryTriggerEconomicEvent use this switch.
  Args[0].SetInt(14);
end;

function ProtectorateEconomicNews: Boolean;
begin
  Result := EconomicNews;
end;

procedure ClanPeace(Args: array of TVarEC; Code: TCodeEC);
begin
  PeaceWithClan := Args[1].GetInt <> 0;
  Args[0].SetInt(1);
end;

procedure ScoreMark(Args: array of TVarEC; Code: TCodeEC);
begin
  MarkScore := Args[1].GetInt <> 0;
  Args[0].SetInt(1);
end;

function ProtectorateScore: Boolean;
begin
  Result := MarkScore;
end;

procedure HQCatch(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt >= 0 then
    CatchAtHQ := Args[1].GetInt <> 0;
  Args[0].SetInt(1);
end;

procedure ProtectorateDocked(Ship: TObject);
var
  Station: TShip;
  Info: PCustomShipInfo;
  Args: array[0..3] of TVarEC;
  I, J: Integer;
begin
  if not CatchAtHQ or (Ship = GetPlayer) then
    Exit;
  Station := TShip(Ship).DockedTo;
  if (Station = nil) or (Station.CustomShipInfos = nil) then
    Exit;
  for I := 0 to Station.CustomShipInfos.Count - 1 do
  begin
    Info := Station.CustomShipInfos[I];
    if Info.DeleteQueued or (Info.TypeName <> 'ShuMercsHQ_HQCatch') then
      Continue;
    // The mod checks eligibility and handles the ship and its cargo itself.
    for J := 0 to High(Args) do
      Args[J] := TVarEC.Create(vkEmpty);
    try
      Args[1].SetString('Mod_ShuMercsHQ');
      Args[2].SetString('ShuHQCatch');
      Args[3].SetDword(PtrUInt(Ship));
      SF_RunFunctionFromScript(Args, nil);
    finally
      for J := 0 to High(Args) do
        Args[J].Free;
    end;
    Exit;
  end;
end;

function TerritoryCount: Integer;
begin
  Result := Territory.Count;
end;

function TerritoryContains(Id: Cardinal): Boolean;
begin
  Result := Territory.IndexOf(IntToStr(Id)) >= 0;
end;

function ProtectorateScienceWindow(Station: TObject): Boolean;
begin
  Result := ScienceWindow and (Station is TShip) and (TShip(Station).TypeNameOverrideKey = 'ProtScience');
end;

procedure SpaceWin(Args: array of TVarEC; Code: TCodeEC);
begin
  ScienceWindow := True;
  Args[0].SetInt(1);
end;

procedure MapInit(Args: array of TVarEC; Code: TCodeEC);
begin
  MapActive := True;
  Args[0].SetInt(1); // galaxy map name color
end;

procedure TerrName(Args: array of TVarEC; Code: TCodeEC);
begin
  MapKey := Copy(Args[1].GetString, 1, 63);
  Args[0].SetInt(Length(MapKey));
end;

function ProtectorateMapColor(Star: TObject): WideString;
begin
  Result := TStar(Star).Status.CustomFaction;
  if MapActive and (TerritoryMode = 1) and (Result = '') and (TStar(Star).ControlFaction = sfCoalition)
      and TerritoryContains(TStar(Star).Id) then
    Result := MapKey;
end;

procedure TypeInit(Args: array of TVarEC; Code: TCodeEC);
begin
  TypeActive := True;
  Args[0].SetInt(2); // long ship type and short station caption
end;

procedure TypeClear(Args: array of TVarEC; Code: TCodeEC);
begin
  TypeCount := 0;
  Args[0].SetInt(TypeCount);
end;

procedure TypeSet(Args: array of TVarEC; Code: TCodeEC);
var
  I, Kind: Integer;
  Id: Cardinal;
begin
  Id := Args[1].GetInt;
  Kind := Args[2].GetInt;
  I := 0;
  while (I < TypeCount) and (TypesById[I].Id <> Id) do
    Inc(I);
  if (Kind > 0) and (I < Length(TypesById)) then
  begin
    TypesById[I].Id := Id;
    TypesById[I].Kind := Kind;
    if I = TypeCount then
      Inc(TypeCount);
  end
  else if I < TypeCount then
  begin
    Dec(TypeCount);
    TypesById[I] := TypesById[TypeCount];
  end;
  Args[0].SetInt(TypeCount);
end;

function ProtectorateTypeKey(Id: Cardinal): WideString;
const
  Keys: array[1..3] of WideString = ('ProtKC', 'ProtHead', 'ProtWar');
var
  I: Integer;
begin
  Result := '';
  if TypeActive then
    for I := 0 to TypeCount - 1 do
      if (TypesById[I].Id = Id) and (TypesById[I].Kind in [1..3]) then
        Exit(Keys[TypesById[I].Kind]);
end;

procedure StRelFix(Args: array of TVarEC; Code: TCodeEC);
var
  I, J, Index, Minimum, Count: Integer;
  Star: TStar;
  Station: TShip;
  Player: TPlayer;
  Key: WideString;
begin
  Args[0].SetInt(0);
  Player := GetPlayer;
  if (Galaxy = nil) or (Player = nil) or (Territory.Count = 0) or not (Player.PilotRace in [oiMaloc..oiGaal]) then
    Exit;
  Index := Galaxy.Rangers.IndexOf(Player);
  if Index < 0 then
    Exit;
  Count := 0;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if not TerritoryContains(Star.Id) then
      Continue;
    for J := 0 to Star.Ships.Count - 1 do
    begin
      Station := Star.Ships[J];
      if not (Station.TypeId in [rstRangerCenter..rstCustomStation]) or (Station.EnemyShip = Player)
          or (Station.RangerRelations = nil) or (Index >= Station.RangerRelations.Count)
          or not (Station.PilotRace in [oiMaloc..oiGaal]) then
        Continue;
      Key := Station.TypeNameOverrideKey;
      if not ProtectorateShip(Station) and ((Pos('MercHQ', Key) = 1) or (Pos('MB', Key) = 1)
          or (not (Station.TypeId in [rstBusinessCenter, rstMedicalBase]) and (Key <> 'TC') and (Key <> 'TC_licensed'))) then
        Continue;
      Minimum := OwnerRelations[RaceToOwner(Station.PilotRace), RaceToOwner(Player.PilotRace)];
      if PtrUInt(Station.RangerRelations[Index]) < Minimum then
      begin
        Station.RangerRelations[Index] := Pointer(PtrUInt(Minimum));
        Inc(Count);
      end;
    end;
  end;
  Args[0].SetInt(Count);
end;

procedure WbAtk(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt >= 0 then
    AttackCount := Min(2, Args[1].GetInt);
  Args[0].SetInt(AttackCount);
end;

procedure NstMode(Args: array of TVarEC; Code: TCodeEC);
begin
  StationPeace := Args[1].GetInt > 0;
  Args[0].SetInt(Ord(StationPeace));
end;

function HolderMask(Star: TStar): Integer;
var
  I, J: Integer;
  Planet: TPlanet;
  Ship: TShip;
  Outside: Boolean;

  function StandingBit: Integer;
  begin
    if ProtectorateShip(Ship) then
      Exit(0);
    case Ship.CurrentStanding of
      ssDominator: Result := 4;
      ssCoalitionMilitary, ssCoalitionActive: Result := 2 * Ord(Ship.TypeId <> rstBusinessCenter);
      ssPirateActive, ssPirateMilitary: Result := 8;
      ssCustom: Result := 16;
    else
      Result := 0;
    end;
  end;

begin
  Result := 0;
  Outside := (TerritoryMode <> 0) and (Star.ControlFaction <> sfDominators) and not TerritoryContains(Star.Id);
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (Ship = GetPlayer) or Ship.InHyperspace or (Ship.DockedTo <> nil)
        or ((Ship is TTranclucator) and (GetPlayer <> nil) and (TTranclucator(Ship).OwnerShip = GetPlayer))
        or ((Ship.CurrentPlanet <> nil) and (Ship.CurrentPlanet.OwnerId = oiUninhabited)) then
      Continue;
    if Outside and (Ship.TypeId in [rstRangerCenter..rstScienceBase, rstDominion])
        and ((Ship.TypeNameOverrideKey = '') or (Copy(Ship.TypeNameOverrideKey, Length(Ship.TypeNameOverrideKey) - 8, 9) = '_licensed'))
        and ((Ship.TypeId in [rstPirateBase, rstDominion]) or ((not StationPeace or (Galaxy.CoalitionDefeatedTurn <> 0))
        and (Ship.CurrentStanding in [ssCoalitionMilitary, ssCoalitionActive]))) then
      Result := Result or 32;
    if Ship.TypeId <> rstPirateBase then
      Result := Result or StandingBit
    else if Outside then
    begin
      if Star.ControlFaction = sfCoalition then
        Result := Result or 2
      else
        Result := Result or 8;
    end;
  end;
  for I := 0 to Star.Planets.Count - 1 do
  begin
    Planet := Star.Planets[I];
    if not Planet.IsCoalitionOwned or (Planet.Warriors = nil) or ProtectorateName(Planet.CustomFaction) then
      Continue;
    for J := 0 to Planet.Warriors.Count - 1 do
    begin
      Ship := Planet.Warriors[J];
      if (Ship.CurrentStar = Star) and not Ship.InHyperspace then
        Result := Result or StandingBit;
    end;
  end;
end;

procedure StarHolders(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
begin
  Star := TStar(Args[1].GetDword);
  if Star = nil then
    Args[0].SetInt(0)
  else if not IsLiveGameObject(Star) or not (TObject(Star) is TStar) then
    raise EScriptImportError.Create(UnicodeString('Invalid object handle (expected TStar)'))
  else
    Args[0].SetInt(HolderMask(Star));
end;

procedure TerrSet(Args: array of TVarEC; Code: TCodeEC);
var
  Text: WideString;
  I, Id: Integer;
begin
  Text := Args[1].GetString;
  Territory.Clear;
  for I := 0 to CountDelimitedPartsW(Text, ',') - 1 do
  begin
    Id := StrToIntDef(Trim(ExtractDelimitedPartW(Text, I, ',')), 0);
    if (Id > 0) and (Territory.Count < 256) then
      Territory.Add(IntToStr(Id));
  end;
  Args[0].SetInt(Territory.Count);
end;

procedure TerrHasDll(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(Ord(Territory.IndexOf(IntToStr(Args[1].GetInt)) >= 0));
end;

procedure TerrMode(Args: array of TVarEC; Code: TCodeEC);
var
  Mode: Integer;
begin
  Mode := Args[1].GetInt;
  if Mode < 0 then
  begin
    // ProtCondSync uses the previous state mask to remove stale UI on load.
    Mode := 2 * Ord(Territory.Count > 0) or ClearCampaignModes;
    KillConstellation := 0;
    TypeCount := 0;
    StationPeace := False;
    AttackCount := 0;
    BattleCount := 0;
    DecisionCount := 0;
    ResetCount := 0;
    Territory.Clear;
    TerritoryMode := 0;
    PeaceWithClan := False;
    OwnGreeting := 0;
  end
  else
    TerritoryMode := Mode;
  Args[0].SetInt(Mode);
end;

function KillSide(Ship: TShip): Integer;
begin
  if (Ship = GetPlayer) or (Faction(Ship) = Protectorate) or ((GetPlayer <> nil) and (Ship.PartnerShip = GetPlayer)) then
    Exit(0);
  case Ship.CurrentStanding of
    ssCoalitionMilitary..ssCoalitionPassive: Result := 1;
    ssPiratePassive..ssPirateMilitary: Result := 2;
  else
    Result := -1;
  end;
end;

function FindBattle(Id: Cardinal): Integer;
var
  I: Integer;
begin
  for I := 0 to BattleCount - 1 do
    if Battles[I].StarId = Id then
      Exit(I);
  Result := -1;
end;

procedure ProtectorateRecordKill(Killer, Victim: TObject);
var
  Ship: TShip;
  Target: TStarFaction;
  I, J, Side: Integer;
begin
  if not MercKills or not (TShip(Killer).TypeId in [stRanger..stWarrior]) then
    Exit;
  Ship := TShip(Victim);
  if (Ship.CurrentStar = nil) or (Ship.TypeId > stWarrior) or (Ship.CurrentStanding = ssCustom) then
    Exit;
  if Ship.TypeId = stKling then
    Target := sfDominators
  else if (Ship.OwnerId = oiPirate) and (Ship.TypeId <> stTransport) then
    Target := sfPirates
  else if Ship.OwnerId in [oiMaloc..oiGaal] then
    Target := sfCoalition
  else
    Exit;
  Side := KillSide(TShip(Killer));
  if Side < 0 then
    Exit;
  I := FindBattle(Ship.CurrentStar.Id);
  if I < 0 then
  begin
    if BattleCount < Length(Battles) then
    begin
      I := BattleCount;
      Inc(BattleCount);
    end
    else
    begin
      I := 0;
      for J := 1 to High(Battles) do
        if Battles[J].Turn < Battles[I].Turn then
          I := J;
    end;
    Battles[I].StarId := Ship.CurrentStar.Id;
    FillChar(Battles[I].Kills, SizeOf(Battles[I].Kills), 0);
  end
  else if Galaxy.CurrentTurn - Battles[I].Turn > 40 then
    FillChar(Battles[I].Kills, SizeOf(Battles[I].Kills), 0);
  Battles[I].Turn := Galaxy.CurrentTurn;
  if Battles[I].Kills[Target, Side] < High(Word) then
    Inc(Battles[I].Kills[Target, Side]);
end;

procedure ForgetBattle(Id: Cardinal);
var
  I: Integer;
begin
  I := FindBattle(Id);
  if I >= 0 then
  begin
    Dec(BattleCount);
    Battles[I] := Battles[BattleCount];
  end;
end;

function KillCount(Star: TStar; Target: TStarFaction; Side: Integer): Integer;
var
  I: Integer;
  Ship: TShip;
begin
  I := FindBattle(Star.Id);
  if (I >= 0) and (Galaxy.CurrentTurn - Battles[I].Turn <= 40)
      and ((Battles[I].Kills[Target, 0] or Battles[I].Kills[Target, 1] or Battles[I].Kills[Target, 2]) <> 0) then
    Exit(Battles[I].Kills[Target, Side]);
  // The DLL does not serialize its cache. After loading, use saved ship statistics.
  Result := 0;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (Ship is TNormalShip) and (Ship.TypeId in [stRanger..stWarrior]) and not Ship.InHyperspace and (KillSide(Ship) = Side) then
      Inc(Result, TNormalShip(Ship).CurrentSystemKills.ByFaction[Target]);
  end;
end;

procedure ProtectorateLiberation(System: TObject);
var
  Star: TStar;
  I, ConId: Integer;
  Won: Boolean;
begin
  if (TerritoryMode <> 1) or not CampaignNewsEnabled then
    Exit;
  Star := TStar(System);
  ConId := 0;
  if Star.Constellation <> nil then
    ConId := Star.Constellation.Id;
  Won := (Star.Status.CustomFaction = '') and (ConId <> 20) and ((KillConstellation = 0) or (ConId = KillConstellation))
      and (KillCount(Star, Star.ControlFaction, 0) > KillCount(Star, Star.ControlFaction, 1)) and ((HolderMask(Star) and 32) = 0);
  ForgetBattle(Star.Id);
  I := 0;
  while (I < DecisionCount) and (Decisions[I].StarId <> Star.Id) do
    Inc(I);
  if I = Length(Decisions) then
  begin
    Move(Decisions[1], Decisions[0], High(Decisions) * SizeOf(Decisions[0]));
    Dec(I);
  end
  else if I = DecisionCount then
    Inc(DecisionCount);
  Decisions[I].StarId := Star.Id;
  Decisions[I].Turn := Galaxy.CurrentTurn;
  Decisions[I].Winner := Ord(Won);
end;

function LostPirateContest(System: TObject): Boolean;
var
  I: Integer;
  Star: TStar;
begin
  Star := TStar(System);
  for I := 0 to ResetCount - 1 do
    if (Star.Id = ResetStars[I].StarId) and (Galaxy.CurrentTurn - ResetStars[I].Turn in [0, 1]) then
      Exit((HolderMask(Star) and 30) = 8);
  Result := False;
end;

procedure ClearSystemKills(Star: TStar);
var
  I: Integer;
  Ship: TShip;
begin
  ForgetBattle(Star.Id);
  I := 0;
  while (I < ResetCount) and (ResetStars[I].StarId <> Star.Id) do
    Inc(I);
  if I = Length(ResetStars) then
  begin
    Move(ResetStars[1], ResetStars[0], High(ResetStars) * SizeOf(ResetStars[0]));
    Dec(I);
  end
  else if I = ResetCount then
    Inc(ResetCount);
  ResetStars[I].StarId := Star.Id;
  ResetStars[I].Turn := Galaxy.CurrentTurn;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (Ship is TNormalShip) and (Ship.TypeId in [stRanger..stWarrior]) and (KillSide(Ship) = 0) then
      FillChar(TNormalShip(Ship).CurrentSystemKills, SizeOf(TSystemKillCounts), 0);
  end;
end;

procedure Kill(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
  Action, I: Integer;
begin
  Action := Args[1].GetInt;
  if Action = 0 then
  begin
    BattleCount := 0;
    DecisionCount := 0;
    ResetCount := 0;
    KillConstellation := 0;
    Args[0].SetInt(1);
    Exit;
  end;
  if Action = 5 then
  begin
    KillConstellation := Args[3].GetInt;
    Args[0].SetInt(KillConstellation);
    Exit;
  end;
  if not (Action in [1..4, 6]) then
    raise EScriptImportError.Create('Unsupported ProtKill action ' + UnicodeString(IntToStr(Action)));
  Star := TStar(Args[2].GetDword);
  Args[0].SetInt(-Ord(Action = 1));
  if Star = nil then
    Exit;
  if not IsLiveGameObject(Star) or not (TObject(Star) is TStar) then
    raise EScriptImportError.Create(UnicodeString('Invalid object handle (expected TStar)'));
  case Action of
    1:
      for I := 0 to DecisionCount - 1 do
        if (Decisions[I].StarId = Star.Id) and (Galaxy.CurrentTurn - Decisions[I].Turn in [0, 1]) then
          Args[0].SetInt(Decisions[I].Winner);
    2..4:
      if Args[3].GetInt in [0..2] then
        Args[0].SetInt(KillCount(Star, TStarFaction(Args[3].GetInt), Action - 2));
    6:
    begin
      ClearSystemKills(Star);
      Args[0].SetInt(1);
    end;
  end;
end;

procedure MapVersion(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(25);
end;

function NewKeyList: TStringList;
begin
  Result := TStringList.Create;
  Result.CaseSensitive := True;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
end;

procedure TerronLock(Args: array of TVarEC; Code: TCodeEC);
begin
  if Galaxy = nil then
  begin
    Args[0].SetInt(-2);
    Exit;
  end;
  // Positive turn numbers belong to the original campaign.
  if Args[1].GetInt > 0 then
  begin
    if Galaxy.TerronWeaponLockTurn = 0 then
      Galaxy.TerronWeaponLockTurn := -1;
  end
  else if Galaxy.TerronWeaponLockTurn = -1 then
    Galaxy.TerronWeaponLockTurn := 0;
  Args[0].SetInt(Galaxy.TerronWeaponLockTurn);
end;

procedure KellerMortal(Args: array of TVarEC; Code: TCodeEC);
begin
  if Args[1].GetInt >= 0 then
    KellerMortalArmed := Args[1].GetInt <> 0;
  Args[0].SetInt(1);
end;

function ConsumeKellerProtection(IsKeller: Boolean): Boolean;
begin
  // The next potentially lethal hit consumes the override even for another victim.
  Result := IsKeller and not KellerMortalArmed;
  KellerMortalArmed := False;
end;

procedure RegisterExports;

  procedure Defer(const Path, Signature: WideString);
  begin
    RegisterNativeScriptFunction(Path, Signature, nil);
  end;

begin
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtMapVersion', @MapVersion);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtRelInit', @RelInit);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtRelSet,int,int', @RelSet);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtClanPeace,int', @ClanPeace);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTerrHasDll,int', @TerrHasDll);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTerrMode,int', @TerrMode);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTerrSet,str', @TerrSet);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtAltAdd,str', @AltAdd);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtAltOn,int', @AltOn);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtAltOwn,int', @AltOwn);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtHQCatch,int', @HQCatch);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtMercKill,int', @MercKill);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtSeriesSet,int,int', @SeriesSet);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtSelfFollow,int', @SelfFollow);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtExeOk', @ExeOk);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtBountyLine,str,str,int', @BountyLine);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtAltCond,str,int', @AltCond);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtCallBlock,int', @CallBlock);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtKill,int,dword,int', @Kill);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtEconNews,int', @EconNews);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtScoreMark,int', @ScoreMark);

  // The script binds its entire campaign API before starting a new game.
  // Only these audited signatures can be bound ahead of implementation.
  // The dispatcher rejects any attempt to invoke a deferred export.
  Defer(LibraryPath, 'int,ProtShotArm,int,int,int');
  Defer(LibraryPath, 'int,ProtShotInit');
  RegisterFactionImports(RanksPath, LibraryPath);
  RegisterOffensiveImports(LibraryPath);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtHullInit', @HullInit);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtHullKind,int', @HullKind);
  RegisterArmyImports(LibraryPath);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtOwnBadge,int', @OwnBadge);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtDropBoxOn', @DropBoxOn);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtGhostFix,int', @GhostFix);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtMapInit', @MapInit);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTerrName,str', @TerrName);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTypeInit', @TypeInit);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTypeClear', @TypeClear);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTypeSet,int,int', @TypeSet);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtStRelFix', @StRelFix);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtNstMode,int', @NstMode);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtStarHolders,dword', @StarHolders);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtWbAtk,int', @WbAtk);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtFire,int', @Fire);
  RegisterCampaignImports(LibraryPath);
  Defer(LibraryPath, 'int,ProtRenKit,str,str,str');
  Defer(LibraryPath, 'int,ProtVideo,int');
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtTerronLock,int', @TerronLock);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtSpaceWin', @SpaceWin);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtKellerMortal,int', @KellerMortal);
  Defer(LibraryPath, 'int,ProtCamo,dword,int');
end;

initialization
  InitCriticalSection(StateLock);
  Territory := NewKeyList;
  AltKeys := NewKeyList;
  ConditionalKeys := NewKeyList;
  ResetProtectorate;
  RegisterExports;
finalization
  ConditionalKeys.Free;
  Territory.Free;
  AltKeys.Free;
  DoneCriticalSection(StateLock);
end.
