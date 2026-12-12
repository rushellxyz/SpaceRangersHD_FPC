unit ProtectorateCampaign;

{$I GameOptions.inc}

interface

procedure RegisterCampaignImports(const Path: WideString);
function ClearCampaignModes: Integer;
procedure ResetCampaign;
function ProtectorateSaveBadge: Boolean;
function CoalitionAwardsBlocked(Ship: TObject): Boolean;
function CampaignNewsEnabled: Boolean;
function CoalitionNewsMuted: Boolean;
function OperativeTitles: Boolean;
function FleetTargetsAllowed(Ship: TObject): Boolean;
function HandleFleetCombat(Ship: TObject): Boolean;
function BlockRCWin(const Name: WideString): Boolean;

implementation

uses
  SysUtils, EC_Expression, GameObjectRegistry, GameScriptLibrary, NativeScriptLibrary,
  aGalaxy, aGalaxyStruct, aItem, aPlanet, ProtectorateNative, aShip, aRanger, aScript, aPlayer, GR_Main, ShuMercsNative;

type
  TCampaignParameters = array[0..21] of Integer;

const
  DefaultParameters: TCampaignParameters = (20, 45, 25, 300, 5, 7, 35, 0, -1, 5, 5, 2, 9, 35, 4, 20, 3, 1, 3, 7, 1, 10);

var
  RCWinDisabled, NewsDisabled, SaveBadge, MuteNews, BlockAwards, OperativeMode: Boolean;
  FleetEnabled: Boolean;
  FleetCursor: Integer;
  FleetSeed: Cardinal;
  NewsHooks, OperativeHooks: Integer;
  Parameters: TCampaignParameters;
  ParametersQueried: array[1..2] of Boolean;

function ClearCampaignModes: Integer;
begin
  Result := Ord(SaveBadge) or (Ord(MuteNews or BlockAwards) shl 2) or (Ord(OperativeMode) shl 3);
  SaveBadge := False;
  MuteNews := False;
  BlockAwards := False;
  OperativeMode := False;
end;

procedure ResetCampaign;
begin
  ClearCampaignModes;
  RCWinDisabled := False;
  NewsDisabled := False;
  FleetEnabled := False;
  FleetCursor := 0;
  FleetSeed := 0;
  NewsHooks := 0;
  OperativeHooks := 0;
  Parameters := DefaultParameters;
  FillChar(ParametersQueried, SizeOf(ParametersQueried), 0);
end;

function ProtectorateSaveBadge: Boolean;
begin
  Result := SaveBadge;
end;

procedure SaveEmblem(Args: array of TVarEC; Code: TCodeEC);
begin
  SaveBadge := Args[1].GetInt > 0;
  // The save header and new-slot preview each have pirate and race paths.
  Args[0].SetInt(4);
end;

function IsOperative(Ship: TObject): Boolean;
begin
  Result := (Ship is TRanger) and (TShip(Ship).TypeId = stRanger) and (TShip(Ship).TypeNameOverrideKey = 'ProtOperative');
end;

function CoalitionAwardsBlocked(Ship: TObject): Boolean;
begin
  Result := (NewsHooks > 0) and BlockAwards and ((Ship = GetPlayer) or IsOperative(Ship)
      or ((TShip(Ship).TypeId = stTransport) and (TShip(Ship).ScriptShip <> nil)
          and ((TShip(Ship).TypeNameOverrideKey = 'ProtFleetE') or (TShip(Ship).TypeNameOverrideKey = 'ProtFleetL')
              or (TShip(Ship).TypeNameOverrideKey = 'ProtFleetT'))));
end;

function CoalitionNewsMuted: Boolean;
begin
  Result := (NewsHooks > 0) and MuteNews;
end;

procedure NewsInit(Args: array of TVarEC; Code: TCodeEC);
const
  // Report only the call sites backed by native filtering.
  KillAwards = 1;
  QuestFailureAwards = 1;
  PromotionNotice = 1;
begin
  NewsHooks := KillAwards + QuestFailureAwards + PromotionNotice;
  Args[0].SetInt(NewsHooks);
end;

function CampaignNewsEnabled: Boolean;
begin
  Result := (NewsHooks > 0) and not NewsDisabled;
end;

procedure NewsSet(Args: array of TVarEC; Code: TCodeEC);
begin
  NewsDisabled := Args[1].GetInt = 0;
  Args[0].SetInt(NewsHooks);
end;

procedure NewsMute(Args: array of TVarEC; Code: TCodeEC);
begin
  MuteNews := (Args[1].GetInt and 1) <> 0;
  BlockAwards := (Args[1].GetInt and 2) <> 0;
  Args[0].SetInt(NewsHooks);
end;

procedure AwardMedal(Args: array of TVarEC; Code: TCodeEC);
var
  Before: Integer;
begin
  if GetPlayer = nil then
  begin
    Args[0].SetInt(-1);
    Exit;
  end;
  Before := 0;
  if GetPlayer.AwardIds <> nil then
    Before := GetPlayer.AwardIds.Count;
  GetPlayer.AwardRandomMedal;
  if (GetPlayer.AwardIds = nil) or (GetPlayer.AwardIds.Count <= Before) then
    Args[0].SetInt(-2)
  else
    Args[0].SetInt(PtrUInt(GetPlayer.AwardIds.Last));
end;

function OperativeTitles: Boolean;
begin
  Result := (OperativeHooks > 0) and OperativeMode;
end;

procedure OpInit(Args: array of TVarEC; Code: TCodeEC);
begin
  // One title replacement check for each of the three ranger careers.
  OperativeHooks := Ord(High(TRangerCareer)) + 1;
  Args[0].SetInt(OperativeHooks);
end;

procedure OpMode(Args: array of TVarEC; Code: TCodeEC);
var
  Career: TRangerCareer;
begin
  OperativeMode := Args[1].GetInt <> 0;
  if OperativeMode and (Galaxy <> nil) then
    for Career := Low(TRangerCareer) to High(TRangerCareer) do
      if not IsOperative(Galaxy.EminentCareerShips[Career]) then
        Galaxy.EminentCareerShips[Career] := nil;
  Args[0].SetInt(OperativeHooks);
end;

procedure OpParam(Args: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
begin
  Index := Args[1].GetInt;
  case Index of
    -2, -1:
    begin
      Args[0].SetInt(Ord(ParametersQueried[-Index]));
      ParametersQueried[-Index] := True;
    end;
    0..High(Parameters):
    begin
      Parameters[Index] := Args[2].GetInt;
      Args[0].SetInt(1);
    end;
  else
    Args[0].SetInt(0);
  end;
end;

procedure OpEminent(Args: array of TVarEC; Code: TCodeEC);
var
  Index: Integer;
  Ship: TObject;
begin
  Args[0].SetInt(0);
  Index := Args[1].GetInt;
  if (Galaxy = nil) or (Index < 0) or (Index > Ord(High(TRangerCareer))) then
    Exit;
  Ship := TObject(Args[2].GetDword);
  if (Ship <> nil) and (not IsLiveGameObject(Ship) or not IsOperative(Ship)) then
    Exit;
  Galaxy.EminentCareerShips[TRangerCareer(Index)] := Ship;
  Args[0].SetInt(1);
end;

procedure OpTitlePick(Args: array of TVarEC; Code: TCodeEC);
var
  I, Index, Score, BestScore, IncumbentScore: Integer;
  Candidate, Best, Incumbent: TShip;
begin
  Args[0].SetDword(0);
  Index := Args[1].GetInt;
  if (Galaxy = nil) or (Index < 0) or (Index > 1) then
    Exit;
  Incumbent := TShip(Galaxy.EminentCareerShips[TRangerCareer(Index)]);
  IncumbentScore := -1;
  Best := nil;
  BestScore := 0;
  for I := 0 to Galaxy.Rangers.Count - 1 do
  begin
    Candidate := Galaxy.Rangers[I];
    if not IsOperative(Candidate) or (Candidate.ScriptShip = nil) then
      Continue;
    // The mod packs completed assignments and raids into one script field.
    Score := Integer(TScriptShip(Candidate.ScriptShip).Data[3]);
    if Index = 0 then
      Score := Score mod 1000
    else
      Score := Score div 1000;
    if Candidate = Incumbent then
      IncumbentScore := Score;
    if Score > BestScore then
    begin
      Best := Candidate;
      BestScore := Score;
    end;
  end;
  if (Best = nil) or (Best = Incumbent) then
    Exit;
  if IncumbentScore < 0 then
  begin
    if BestScore < Args[2].GetInt then
      Exit;
  end
  else if BestScore < Int64(IncumbentScore) + Args[3].GetInt then
    Exit;
  Args[0].SetDword(PtrUInt(Best));
end;

procedure OpRanks(Args: array of TVarEC; Code: TCodeEC);
var
  I, Count: Integer;
  Ranger: TRanger;
begin
  Count := 0;
  if Galaxy <> nil then
    for I := 0 to Galaxy.Rangers.Count - 1 do
    begin
      Ranger := Galaxy.Rangers[I];
      if not IsOperative(Ranger) then
        Continue;
      Inc(Count);
      Ranger.TryPromoteRank;
      AssignProtectorateRank(Ranger.Id, Ranger.Rank);
    end;
  Args[0].SetInt(Count);
end;

function FleetKind(Ship: TShip): WideChar;
begin
  Result := #0;
  if (Ship = nil) or (Ship.TypeId <> stTransport) or (Ship.ScriptShip = nil)
      or (Length(Ship.TypeNameOverrideKey) < 10) or (Copy(Ship.TypeNameOverrideKey, 1, 9) <> 'ProtFleet') then
    Exit;
  case Ship.TypeNameOverrideKey[10] of
    'E', 'L', 'T': Result := Ship.TypeNameOverrideKey[10];
  end;
end;

function FleetTargetsAllowed(Ship: TObject): Boolean;
begin
  Result := not FleetEnabled or (FleetKind(TShip(Ship)) <> 'E') or ((TScriptShip(TShip(Ship).ScriptShip).Data[3] and 1) <> 0);
end;

function HandleFleetCombat(Ship: TObject): Boolean;
var
  S, Enemy: TShip;
  Kind: WideChar;
begin
  Result := False;
  if not FleetEnabled then
    Exit;
  S := TShip(Ship);
  Kind := FleetKind(S);
  if Kind = #0 then
    Exit;
  Result := True;
  Enemy := S.EnemyShip;
  if (TScriptShip(S.ScriptShip).Data[3] and 1) <> 0 then
  begin
    if Enemy <> nil then
      S.EngageEnemyShip;
  end
  else if (Kind <> 'E') and (Enemy <> nil) and ((Enemy.OrderTarget = S) or (Enemy.EnemyShip = S)) then
    S.EngageEnemyShip
  else if S.Order = soFollowShip then
    S.OrderNone(False);
end;

procedure FleetInit(Args: array of TVarEC; Code: TCodeEC);
begin
  FleetEnabled := True;
  // Two of the original call sites are handled in TTransport.NextDayLogic.
  Args[0].SetInt(2);
end;

procedure FleetAdopt(Args: array of TVarEC; Code: TCodeEC);
var
  I, J: Integer;
  Star: TStar;
  Ship: TShip;
  Planet: TPlanet;
begin
  Args[0].SetDword(0);
  if Galaxy = nil then
    Exit;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if not TerritoryContains(Star.Id) then
      Continue;
    for J := 0 to Star.Ships.Count - 1 do
    begin
      Ship := Star.Ships[J];
      if (Ship = nil) or (Ship = GetPlayer) or (Ship.TypeId <> stTransport) or (Ship.ScriptShip <> nil) then
        Continue;
      // Do not convert a visible ship in front of the player.
      if (GetPlayer <> nil) and not GetPlayer.InHyperspace and (Star = GetPlayer.CurrentStar)
          and (Ship.CurrentPlanet = nil) and (Ship.DockedTo = nil) and not Ship.InHyperspace and (Ship.CurrentStar <> nil) then
        Continue;
      Planet := Ship.HomePlanet;
      if (Planet = nil) or not (Planet.OwnerId in [oiMaloc..oiGaal]) or (Planet.CurrentStar = nil)
          or not TerritoryContains(Planet.CurrentStar.Id) then
        Continue;
      Args[0].SetDword(PtrUInt(Ship));
      Exit;
    end;
  end;
end;

function FleetPopulation(Star: TStar): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to Star.Ships.Count - 1 do
    if FleetKind(Star.Ships[I]) <> #0 then
      Inc(Result);
end;

function FleetRoll: Integer;
begin
  // The DLL uses a separate xorshift32 generator, seeded on first use.
  if FleetSeed = 0 then
    FleetSeed := Cardinal(GetTickCount64) or 1;
  FleetSeed := FleetSeed xor (FleetSeed shl 13);
  FleetSeed := FleetSeed xor (FleetSeed shr 17);
  FleetSeed := FleetSeed xor (FleetSeed shl 5);
  Result := FleetSeed mod 100;
end;

procedure FleetPick(Args: array of TVarEC; Code: TCodeEC);
var
  Planet: TPlanet;
  Star: TStar;
begin
  Args[0].SetDword(0);
  if (Galaxy = nil) or (Galaxy.Planets = nil) then
    Exit;
  if Args[1].GetInt <> 0 then
    FleetCursor := 0;
  if Args[2].GetInt >= Parameters[12] * TerritoryCount then
    Exit;
  while FleetCursor < Galaxy.Planets.Count do
  begin
    Planet := Galaxy.Planets[FleetCursor];
    Inc(FleetCursor);
    if (Planet = nil) or not (Planet.OwnerId in [oiMaloc..oiGaal]) then
      Continue;
    Star := Planet.CurrentStar;
    if (Star = nil) or not TerritoryContains(Star.Id) or ((Star.Constellation <> nil) and (Star.Constellation.Id = 20))
        or (FleetPopulation(Star) >= Parameters[10]) or (Planet.HomeTransportCount >= Parameters[11]) then
      Continue;
    if FleetRoll < Parameters[9] then
    begin
      Args[0].SetDword(PtrUInt(Planet));
      Exit;
    end;
  end;
end;

procedure FleetShopDaily(Args: array of TVarEC; Code: TCodeEC);
const
  ExpiryOrigin = -1000000;
var
  I, J, Removed: Integer;
  Planet: TPlanet;
  Item: TItem;
begin
  Removed := 0;
  if (Galaxy <> nil) and (Galaxy.Planets <> nil) then
    for I := 0 to Galaxy.Planets.Count - 1 do
    begin
      Planet := Galaxy.Planets[I];
      if (Planet = nil) or (Planet.EquipmentShop = nil) then
        Continue;
      for J := Planet.EquipmentShop.Count - 1 downto 0 do
      begin
        Item := Planet.EquipmentShop[J];
        if (Item <> nil) and (Item.Position.X <= ExpiryOrigin) and (Galaxy.CurrentTurn >= ExpiryOrigin - Item.Position.X) then
        begin
          Planet.EquipmentShop.Delete(J);
          Item.Free;
          Inc(Removed);
        end;
      end;
    end;
  Args[0].SetInt(Removed);
end;

procedure QuestsFail(Args: array of TVarEC; Code: TCodeEC);
var
  P: TPlayer;
  Quest: PQuest;
  I, Count: Integer;
begin
  Args[0].SetInt(-1);
  P := GetPlayer;
  if (P = nil) or (Galaxy = nil) then
    Exit;
  Count := 0;
  if P.Quests <> nil then
    for I := 0 to P.Quests.Count - 1 do
    begin
      Quest := P.Quests[I];
      if (Quest = nil) or (Quest.Planet = nil) or (Ord(Quest.QuestType) > Ord(qtDefendShip)) then
        Continue;
      // Defend quests normally succeed on timeout. The side switch forces failure.
      if Quest.QuestType in [qtDefendSystem, qtDefendShip] then
        Quest.QuestType := qtPlanetQuest;
      Quest.DeadlineTurn := Galaxy.CurrentTurn;
      Quest.Successful := False;
      Inc(Count);
    end;
  if Count > 0 then
    P.ProcessQuestTimersAndOutcomes;
  Args[0].SetInt(Count);
end;

procedure ClanLeave(Args: array of TVarEC; Code: TCodeEC);
var
  P: TPlayer;
begin
  Args[0].SetInt(-1);
  P := GetPlayer;
  if P = nil then
    Exit;
  Args[0].SetInt(Ord(P.PirateClanReal));
  P.PirateClanReal := False;
end;

procedure ProgOff(Args: array of TVarEC; Code: TCodeEC);
var
  P: TPlayer;
  Index: TProgramIndex;
  Total: Integer;
begin
  Args[0].SetInt(-1);
  P := GetPlayer;
  if (P = nil) or (Galaxy = nil) then
    Exit;
  Total := 0;
  for Index := Low(TProgramIndex) to High(TProgramIndex) do
  begin
    if P.ProgramRewardStocks[Index] > 0 then
      Inc(Total, P.ProgramRewardStocks[Index]);
    P.ProgramRewardStocks[Index] := 0;
  end;
  P.LastDominatorProgramRewardTurn := Galaxy.CurrentTurn;
  P.DestroyedDominatorHullMass := 0;
  Args[0].SetInt(Total);
end;

procedure InvestOff(Args: array of TVarEC; Code: TCodeEC);
var
  P: TPlayer;
  Project: TCoalitionProject;
  Mask, Total: Integer;
begin
  Args[0].SetInt(-1);
  P := GetPlayer;
  if (P = nil) or (Galaxy = nil) then
    Exit;
  Total := 0;
  Mask := Args[1].GetInt;
  for Project := Low(TCoalitionProject) to High(TCoalitionProject) do
    if ((Mask and (1 shl Ord(Project))) <> 0) and (P.StationServiceLastUseTurns[Project] < Galaxy.CurrentTurn) then
    begin
      P.StationServiceLastUseTurns[Project] := Galaxy.CurrentTurn;
      Inc(Total);
    end;
  Args[0].SetInt(Total);
end;

function BlockRCWin(const Name: WideString): Boolean;
begin
  Result := RCWinDisabled and (Pos('DialogRCWin', Name) = 1);
end;

procedure RCWinBlock(Args: array of TVarEC; Code: TCodeEC);
var
  Index, Removed: Integer;
  Entry: PScriptDialogOverride;
begin
  RCWinDisabled := Args[1].GetInt <> 0;
  Removed := 0;
  if RCWinDisabled and (ScriptDialogOverrides <> nil) then
    for Index := ScriptDialogOverrides.Count - 1 downto 0 do
    begin
      Entry := ScriptDialogOverrides[Index];
      if (Entry <> nil) and BlockRCWin(Entry.DialogName) then
      begin
        ScriptDialogOverrides.Delete(Index);
        Dispose(Entry);
        Inc(Removed);
      end;
    end;
  Args[0].SetInt(1 + Removed * 2);
end;

procedure RegisterCampaignImports(const Path: WideString);
begin
  RegisterNativeScriptFunction(Path, 'int,ProtFleetInit', @FleetInit);
  RegisterNativeScriptFunction(Path, 'dword,ProtFleetPick,int,int', @FleetPick);
  RegisterNativeScriptFunction(Path, 'dword,ProtFleetAdopt', @FleetAdopt);
  RegisterNativeScriptFunction(Path, 'int,ProtFleetShopDaily', @FleetShopDaily);
  RegisterNativeScriptFunction(Path, 'int,ProtClanLeave', @ClanLeave);
  RegisterNativeScriptFunction(Path, 'int,ProtInvestOff,int', @InvestOff);
  RegisterNativeScriptFunction(Path, 'int,ProtProgOff', @ProgOff);
  RegisterNativeScriptFunction(Path, 'int,ProtRCWinBlock,int', @RCWinBlock);
  RegisterNativeScriptFunction(Path, 'int,ProtQuestsFail', @QuestsFail);
  RegisterNativeScriptFunction(Path, 'int,ProtSaveEmblem,int', @SaveEmblem);
  RegisterNativeScriptFunction(Path, 'int,ProtNewsInit', @NewsInit);
  RegisterNativeScriptFunction(Path, 'int,ProtNewsSet,int', @NewsSet);
  RegisterNativeScriptFunction(Path, 'int,ProtNewsMute,int', @NewsMute);
  RegisterNativeScriptFunction(Path, 'int,ProtAwardMedal', @AwardMedal);
  RegisterNativeScriptFunction(Path, 'int,ProtOpInit', @OpInit);
  RegisterNativeScriptFunction(Path, 'int,ProtOpMode,int', @OpMode);
  RegisterNativeScriptFunction(Path, 'int,ProtOpEminent,int,dword', @OpEminent);
  RegisterNativeScriptFunction(Path, 'int,ProtOpParam,int,int', @OpParam);
  RegisterNativeScriptFunction(Path, 'dword,ProtOpTitlePick,int,int,int', @OpTitlePick);
  RegisterNativeScriptFunction(Path, 'int,ProtOpRanks', @OpRanks);
end;

initialization
  ResetCampaign;

end.
