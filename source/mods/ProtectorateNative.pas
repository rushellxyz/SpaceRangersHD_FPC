unit ProtectorateNative;

{$I GameOptions.inc}

interface

uses
  EC_Struct;

procedure MarkProtectorateLoot(Source: TObject; Id: Cardinal; var Origin, Destination: TPointF);
function ProtectorateContainer(Id: Cardinal; const Position: TPointF; Weight: Integer): WideString;

procedure ConfigureProtectorate(Enabled: Boolean);
procedure ProtectorateRecordKill(Killer, Victim: TObject);
function ProtectorateBlocksCall(const Key: WideString): Boolean;
function ProtectorateEconomicNews: Boolean;
function ProtectorateScore: Boolean;
procedure ProtectorateDocked(Ship: TObject);
procedure ResetProtectorate;
function ProtectorateBounty(Ship: TObject): WideString;
function ProtectorateSeriesItem(ModuleIndex: Integer): Boolean;
function ProtectorateMercenaryKill(Ship: TObject): Boolean;
function ProtectorateSkipFollow: Boolean;
function ProtectorateRelation(First, Second: TObject): Integer;
function ProtectorateTextKey(const Key: WideString): WideString;

implementation

uses
  Classes, SysUtils, Math, ProtectorateCampaign, ProtectorateFaction, ProtectorateOffensive,
  EC_Expression, EC_Str,
  GameScriptLibrary, NativeScriptLibrary, GameObjectRegistry,
  GR_Main, aGalaxy, aPlanet, aNormalShip, aGalaxyStruct, aShip, aPlayer, aScript, aScriptFun;

const
  LibraryPath = 'Mods/ShusRangers/RiseOfTheProtectorate/DATA/Script/ShuMercsHQ_Prot.dll';
  RanksPath = 'Mods/ShusRangers/RiseOfTheProtectorate/DATA/Script/ShuMercsHQ_Ranks.dll';

var
  StateLock: TRTLCriticalSection;
  BattleCount: Integer;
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
  DropBoxes: Boolean;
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
    ResetCampaign;
    BadgeModule := -1;
    DropBoxes := False;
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

  function InSpace(Star: TStar): Boolean;
  begin
    Result := (Star <> nil) and (Star.Ships.IndexOf(Ship) >= 0);
  end;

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
          if (Ship = nil) or (Ship.TypeId <> stWarrior) or Ship.InHyperspace or (Ship.LiberationGroup <> nil)
              or (Ship.HomePlanet <> Planet) or InSpace(Ship.CurrentStar)
              or ((Ship.CurrentPlanet <> nil) and InSpace(Ship.CurrentPlanet.CurrentStar))
              or ((Ship.CurrentStar = Planet.CurrentStar) and (Ship.CurrentPlanet = Planet)) then
            Continue;
          Ship.CurrentPlanet := Planet;
          Ship.CurrentStar := Planet.CurrentStar;
          Ship.DockedTo := nil;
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
    Mode := 2 * Ord(Territory.Count > 0);
    BattleCount := 0;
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

procedure Kill(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
  Ship: TShip;
  Action, I, Side, Total: Integer;
  Target: TStarFaction;
begin
  Action := Args[1].GetInt;
  if Action = 0 then
  begin
    BattleCount := 0;
    Args[0].SetInt(1);
    Exit;
  end;
  if (Action < 2) or (Action > 4) then
    raise EScriptImportError.Create('Unsupported ProtKill action ' + UnicodeString(IntToStr(Action)));
  Star := TStar(Args[2].GetDword);
  if (Star = nil) or not (Args[3].GetInt in [0..2]) then
  begin
    Args[0].SetInt(0);
    Exit;
  end;
  if not IsLiveGameObject(Star) or not (TObject(Star) is TStar) then
    raise EScriptImportError.Create(UnicodeString('Invalid object handle (expected TStar)'));
  Target := TStarFaction(Args[3].GetInt);
  Side := Action - 2;
  I := FindBattle(Star.Id);
  if (I >= 0) and (Galaxy.CurrentTurn - Battles[I].Turn <= 40)
      and ((Battles[I].Kills[Target, 0] or Battles[I].Kills[Target, 1] or Battles[I].Kills[Target, 2]) <> 0) then
  begin
    Args[0].SetInt(Battles[I].Kills[Target, Side]);
    Exit;
  end;
  // The native cache is not serialized. Fall back to the ship statistics
  // already present in the save when the script resets it after loading.
  Total := 0;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (Ship is TNormalShip) and (Ship.TypeId in [stRanger..stWarrior]) and not Ship.InHyperspace and (KillSide(Ship) = Side) then
      Inc(Total, TNormalShip(Ship).CurrentSystemKills.ByFaction[Target]);
  end;
  Args[0].SetInt(Total);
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
  Defer(LibraryPath, 'int,ProtGroupInfo,int,int');
  Defer(LibraryPath, 'int,ProtMapInit');
  Defer(LibraryPath, 'int,ProtQuestsFail');
  Defer(LibraryPath, 'int,ProtRCWinBlock,int');
  Defer(LibraryPath, 'int,ProtTruceSweep,int');
  Defer(LibraryPath, 'int,ProtShipStrength,dword');
  Defer(LibraryPath, 'int,ProtShotArm,int,int,int');
  Defer(LibraryPath, 'int,ProtShotInit');
  Defer(LibraryPath, 'int,ProtStarStrength,dword,int');
  Defer(LibraryPath, 'int,ProtPwBegin,dword,int,int');
  Defer(LibraryPath, 'int,ProtPwAdd,dword');
  Defer(LibraryPath, 'int,ProtPwStar,dword,int');
  Defer(LibraryPath, 'int,ProtPwClear,int');
  Defer(LibraryPath, 'int,ProtPwAddTo,dword,int');
  Defer(LibraryPath, 'int,ProtPwUnits,int');
  Defer(LibraryPath, 'int,ProtPwRatio,dword,dword');
  Defer(LibraryPath, 'int,ProtPwChance');
  Defer(LibraryPath, 'int,ProtTerrName,str');
  Defer(LibraryPath, 'int,ProtTypeClear');
  RegisterFactionImports(RanksPath, LibraryPath);
  RegisterOffensiveImports(LibraryPath);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtOwnBadge,int', @OwnBadge);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtDropBoxOn', @DropBoxOn);
  RegisterNativeScriptFunction(LibraryPath, 'int,ProtGhostFix,int', @GhostFix);
  RegisterCampaignImports(LibraryPath);
  Defer(LibraryPath, 'int,ProtTypeInit');
  Defer(LibraryPath, 'int,ProtTypeSet,int,int');
  Defer(LibraryPath, 'int,ProtFleetInit');
  Defer(LibraryPath, 'dword,ProtFleetPick,int,int');
  Defer(LibraryPath, 'dword,ProtFleetAdopt');
  Defer(LibraryPath, 'int,ProtArmyPlan,int,int,int,int,int');
  Defer(LibraryPath, 'dword,ProtArmyPlanStar,int');
  Defer(LibraryPath, 'int,ProtArmyPlanNeed,int');
  Defer(LibraryPath, 'int,ProtArmyPlanAdj,int,int');
  Defer(LibraryPath, 'int,ProtArmyPlanDest,int');
  Defer(LibraryPath, 'dword,ProtArmyPlanPlanet,int');
  Defer(LibraryPath, 'int,ProtArmyFree,dword');
  Defer(LibraryPath, 'dword,ProtArmyStray,int');
  Defer(LibraryPath, 'int,ProtArmyLand,dword');
  Defer(LibraryPath, 'int,ProtRenKit,str,str,str');
  Defer(LibraryPath, 'int,ProtFrontDist,dword');
  Defer(LibraryPath, 'dword,ProtCivStray,int');
  Defer(LibraryPath, 'dword,ProtCivGuest,int');
  Defer(LibraryPath, 'dword,ProtCivAway,dword');
  Defer(LibraryPath, 'int,ProtCivClear,dword');
  Defer(LibraryPath, 'int,ProtCivKick,dword');
  Defer(LibraryPath, 'int,ProtFleetShopDaily');
  Defer(LibraryPath, 'int,ProtHullInit');
  Defer(LibraryPath, 'int,ProtHullKind,int');
  Defer(LibraryPath, 'int,ProtProgOff');
  Defer(LibraryPath, 'int,ProtInvestOff,int');
  Defer(LibraryPath, 'int,ProtClanLeave');
  Defer(LibraryPath, 'int,ProtVideo,int');
  Defer(LibraryPath, 'int,ProtTerronLock,int');
  Defer(LibraryPath, 'int,ProtSpaceWin');
  Defer(LibraryPath, 'int,ProtKellerMortal,int');
  Defer(LibraryPath, 'int,ProtCamo,dword,int');
  Defer(LibraryPath, 'int,ProtStRelFix');
  Defer(LibraryPath, 'int,ProtDom,int,dword,dword');
  Defer(LibraryPath, 'int,ProtWbAtk,int');
  Defer(LibraryPath, 'int,ProtNstMode,int');
  Defer(LibraryPath, 'int,ProtBigOwn,int');
  Defer(LibraryPath, 'int,ProtStarHolders,dword');
  Defer(LibraryPath, 'int,ProtMercPick,dword,dword,int,int');
  Defer(LibraryPath, 'int,ProtFire,int');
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
