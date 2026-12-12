unit ProtectorateFaction;

{$I GameOptions.inc}

interface

uses
  aGalaxyStruct;

procedure RegisterFactionImports(const RanksPath, CampaignPath: WideString);
procedure ResetFaction;
function FactionShipRelation(First, Second: TObject): Integer;
function FactionPlanetRelation(Planet, Visitor: TObject): Integer;
function ProtectorateName(const Name: WideString): Boolean;
function ProtectorateShip(Ship: TObject): Boolean;
function ProtectedGarrison(Planet: TObject): Boolean;
function ProtectorateDefender(Ship: TObject): Boolean;
function ControlStanding(Ship, Star: TObject; Probe: Boolean): TShipStanding;

implementation

uses
  SysUtils, Math, EC_Expression, GameObjectRegistry, GameScriptLibrary, NativeScriptLibrary,
  aGalaxy, aPlanet, aShip, aScript, aPlayer, aTranclucator, GR_Main, ProtectorateNative;

type
  TShipRef = record
    Ship: TShip;
    Id: Cardinal;
  end;

var
  Enabled, GarrisonRules, War: Boolean;
  LastTurn: Integer;
  Headquarters, Guest: TShipRef;

procedure ResetFaction;
begin
  Enabled := False;
  GarrisonRules := False;
  War := False;
  LastTurn := -1;
  Headquarters.Ship := nil;
  Guest.Ship := nil;
end;

function Checked(Value: PtrUInt; Expected: TClass): TObject;
begin
  Result := TObject(Value);
  if (Result <> nil) and (not IsLiveGameObject(Result) or not Result.InheritsFrom(Expected)) then
    raise EScriptImportError.Create('Invalid object handle (expected ' + UnicodeString(Expected.ClassName) + ')');
end;

function Resolve(const Ref: TShipRef): TShip;
begin
  Result := Ref.Ship;
  if (Result <> nil) and (not IsLiveGameObject(Result) or not (TObject(Result) is TShip) or (Result.Id <> Ref.Id)) then
    Result := nil;
end;

procedure SetRef(var Ref: TShipRef; const Args: array of TVarEC);
begin
  Ref.Ship := TShip(Checked(Args[1].GetDword, TShip));
  if Ref.Ship <> nil then
    Ref.Id := Ref.Ship.Id;
  Args[0].SetInt(Ord(Ref.Ship <> nil));
end;

procedure KCSet(Args: array of TVarEC; Code: TCodeEC);
begin
  SetRef(Headquarters, Args);
  LastTurn := -1;
end;

procedure GuestSet(Args: array of TVarEC; Code: TCodeEC);
begin
  SetRef(Guest, Args);
end;

function ProtectorateName(const Name: WideString): Boolean;
begin
  Result := (Name = 'Protectorate') or (Pos('SubFactionProtectorate', Name) = 1);
end;

function ProtectorateShip(Ship: TObject): Boolean;
begin
  Result := (Ship <> nil) and (TShip(Ship).ScriptShip <> nil)
      and ProtectorateName(TScriptShip(TShip(Ship).ScriptShip).StateText);
end;

function Belligerent(Ship: TShip): Boolean;
begin
  Result := (Ship <> nil) and (Ship.ScriptShip <> nil) and (TScriptShip(Ship.ScriptShip).StateText = 'Protectorate');
end;

// The mod changes script faction names when switching between autonomy
// and open war. Only the exact name denotes a hostile custom faction.
// The script calls Refresh after a mid-turn transfer or treaty.
function AtWar(Force: Boolean = False): Boolean;
var
  I, J: Integer;
  Star: TStar;
  Ship: TShip;
begin
  if not Enabled or (Galaxy = nil) then
    Exit(False);
  if not Force and (Galaxy.CurrentTurn = LastTurn) then
    Exit(War);
  LastTurn := Galaxy.CurrentTurn;
  War := True;
  if Belligerent(Resolve(Headquarters)) then
    Exit(True);
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Star := Galaxy.Stars[I];
    if Star.Status.CustomFaction = 'Protectorate' then
      Exit(True);
    for J := 0 to Star.Ships.Count - 1 do
    begin
      Ship := Star.Ships[J];
      if (Ship.CurrentStanding = ssCustom) and Belligerent(Ship) then
        Exit(True);
    end;
  end;
  War := False;
  Result := False;
end;

function Principal(Ship: TShip): TShip;
begin
  if (Ship is TTranclucator) and (TTranclucator(Ship).OwnerShip <> nil) then
    Exit(TTranclucator(Ship).OwnerShip);
  Result := Ship;
end;

function IsCombatant(Ship: TShip): Boolean;
begin
  if Ship = GetPlayer then
    Exit(AtWar);
  Result := (Ship.CurrentStanding = ssCustom) and Belligerent(Ship);
end;

function FactionShipRelation(First, Second: TObject): Integer;
var
  A, B, Member, Other: TShip;
  InA, InB: Boolean;
begin
  Result := -1;
  if not Enabled or (First = nil) or (Second = nil) then
    Exit;
  A := Principal(TShip(First));
  B := Principal(TShip(Second));
  InA := IsCombatant(A);
  InB := IsCombatant(B);
  if not (InA or InB) then
    Exit;
  if (A.EnemyShip = B) or (B.EnemyShip = A) then
    Exit(0);
  if InA and InB then
    Exit(100);
  if InA then
  begin
    Member := A;
    Other := B;
  end
  else
  begin
    Member := B;
    Other := A;
  end;
  if Other = Resolve(Guest) then
    Exit(100);
  if Member = GetPlayer then
  begin
    if (Other.CurrentStanding in [ssCoalitionMilitary..ssCoalitionPassive])
        and (Other.PartnerShip <> Member) and (Other.TypeId <> rstBusinessCenter) then
      Exit(0);
  end
  else if (Other.TypeId in [rstRangerCenter..rstCustomStation])
      and ((Other.CurrentStanding = ssNeutral) or (Other.TypeId = rstBusinessCenter)) then
    Exit(100);
end;

function FactionPlanetRelation(Planet, Visitor: TObject): Integer;
var
  P: TPlanet;
  Ship: TShip;
begin
  Result := -1;
  if not Enabled or (Visitor = nil) then
    Exit;
  P := TPlanet(Planet);
  if (P.CurrentStar = nil) or (P.OwnerId = oiUninhabited) then
    Exit;
  Ship := Principal(TShip(Visitor));
  if Ship = GetPlayer then
  begin
    if (P.CurrentStar.Status.CustomFaction = 'Protectorate') and AtWar then
      Exit(100);
  end
  else if (P.OwnerId in [oiMaloc..oiGaal]) and (P.CurrentStar.Status.CustomFaction = '') and IsCombatant(Ship) then
    Exit(0);
end;

function ProtectedGarrison(Planet: TObject): Boolean;
begin
  Result := GarrisonRules and ProtectorateName(TPlanet(Planet).CustomFaction);
end;

function ProtectorateDefender(Ship: TObject): Boolean;
begin
  Result := GarrisonRules and ProtectorateShip(Ship);
end;

function ControlStanding(Ship, Star: TObject; Probe: Boolean): TShipStanding;
var
  S: TShip;
begin
  S := TShip(Ship);
  Result := S.CurrentStanding;
  if not Enabled then
    Exit;
  if (S = GetPlayer) and AtWar then
    Exit(ssCustom);
  if not (S.TypeId in [rstRangerCenter..rstCustomStation]) then
    Exit;
  if not Probe and not ProtectorateName(TStar(Star).Status.CustomFaction) then
    Exit;
  if S = Resolve(Headquarters) then
  begin
    if AtWar then
      Exit(ssCustom);
    if Result <> ssCustom then
      Exit(ssCoalitionMilitary);
  end
  else if (Result = ssNeutral) or ((S.TypeId = rstBusinessCenter) and (Probe or AtWar)) then
    Exit(ssUnaligned);
end;

procedure FactionInit(Args: array of TVarEC; Code: TCodeEC);
const
  ShipRelations = 1;
  PlanetRelations = 2;
  Presence = $80;
begin
  Enabled := True;
  Args[0].SetInt(ShipRelations or PlanetRelations or Presence);
end;

procedure X28(Args: array of TVarEC; Code: TCodeEC);
begin
  GarrisonRules := True;
  // The planet and defender checks overlap Ranks bits 4 and 5.
  Args[0].SetInt($30);
end;

procedure Chained(Args: array of TVarEC; Code: TCodeEC);
begin
  // Chained reports pre-existing x86 jumps at patched call sites.
  Args[0].SetInt(0);
end;

procedure Refresh(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(Ord(AtWar(True)));
end;

procedure FactionWar(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(Ord(AtWar));
end;

procedure QueryStar(const Args: array of TVarEC; CountOnly: Boolean);
var
  Star: TStar;
  Ship, HQ: TShip;
  I, Ours, Coalition, Mask: Integer;
  Party, Allies, Dominators, Pirates, Custom: Boolean;
begin
  Star := TStar(Checked(Args[1].GetDword, TStar));
  if (Star = nil) or not Enabled or (Galaxy = nil) then
  begin
    Args[0].SetInt(-Ord(not CountOnly));
    Exit;
  end;
  Mask := 0;
  if not CountOnly then
  begin
    Star.GetControlPresence(Party, Allies, Dominators, Pirates, Custom, True);
    Mask := Ord(Allies) * 2 + Ord(Dominators) * 4 + Ord(Pirates) * 8 + Ord(Party) * 32;
  end;
  HQ := Resolve(Headquarters);
  Ours := 0;
  Coalition := 0;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Ship := Star.Ships[I];
    if (CountOnly and (Ship.TypeId in [rstRangerCenter..rstCustomStation])) or Ship.InHyperspace
        or ((Ship.CurrentPlanet <> nil) and (Ship.CurrentPlanet.OwnerId = oiUninhabited))
        or ((Ship.DockedTo <> nil) and (Ship <> GetPlayer)) then
      Continue;
    if (Ship = GetPlayer) or (Ship = HQ) or ProtectorateShip(Ship) then
    begin
      Inc(Ours);
      Mask := Mask or 1;
    end
    else if Ship.CurrentStanding in [ssCoalitionMilitary..ssCoalitionPassive] then
      Inc(Coalition)
    else if Ship.CurrentStanding = ssCustom then
      Mask := Mask or 16;
    if Ship.TypeId = rstBusinessCenter then
      Mask := Mask or 64;
  end;
  if CountOnly then
    Mask := (Min(Ours, 65535) shl 16) or Min(Coalition, 65535);
  Args[0].SetInt(Mask);
end;

procedure StarPresence(Args: array of TVarEC; Code: TCodeEC);
begin
  QueryStar(Args, False);
end;

procedure StarCount(Args: array of TVarEC; Code: TCodeEC);
begin
  QueryStar(Args, True);
end;

function MercenaryPriority(Source, Candidate: TShip; Star: TStar; Wars, Revolt: Integer): Integer;
var
  Binding: TScriptShip;
  Hostile: Boolean;
begin
  Result := -1;
  if (Candidate = nil) or (Candidate = Source) or (Candidate = GetPlayer)
      or (Candidate.CurrentPlanet <> nil) or (Candidate.DockedTo <> nil) or Candidate.InHyperspace
      or (Candidate.CurrentStar = nil) or ProtectorateShip(Candidate) then
    Exit;
  Binding := TScriptShip(Candidate.ScriptShip);
  if Binding <> nil then
  begin
    if (Binding.StateText = 'Klissan') or (Pos('SubFactionKlissan', Binding.StateText) = 1) then
      Exit(0);
    if (Revolt >= 0) and (Source.ScriptShip <> nil) and (Binding.Script <> nil)
        and (Binding.Script = TScriptShip(Source.ScriptShip).Script) and (Binding.GroupIndex = Revolt) then
      Exit(1);
  end;
  if Candidate.TypeId = rstPirateBase then
  begin
    if TerritoryContains(Star.Id) or (Star.ControlFaction <> sfCoalition) then
      Hostile := (Wars and 2) <> 0
    else
      Hostile := (Wars and 1) <> 0;
  end
  else
    case Candidate.CurrentStanding of
      ssDominator: Hostile := True;
      ssPirateActive, ssPirateMilitary: Hostile := (Wars and 2) <> 0;
      ssCoalitionMilitary, ssCoalitionActive: Hostile := ((Wars and 1) <> 0) and (Candidate.TypeId <> rstBusinessCenter);
      else Hostile := False;
    end;
  if not Hostile then
    Exit;
  if Candidate.TypeId >= rstRangerCenter then
    Result := 4
  else if Candidate.TypeId = stRanger then
    Result := 3
  else
    Result := 2;
end;

procedure MercPick(Args: array of TVarEC; Code: TCodeEC);
var
  I, Priority, BestPriority, Wars, Revolt: Integer;
  Source, Candidate, Best: TShip;
  Star: TStar;
  Distance, BestDistance: Single;
begin
  Args[0].SetDword(0);
  Source := TShip(Checked(Args[1].GetDword, TShip));
  Star := TStar(Checked(Args[2].GetDword, TStar));
  if (Source = nil) or (Star = nil) then
    Exit;
  Wars := Args[3].GetInt;
  Revolt := Args[4].GetInt;
  Best := nil;
  BestDistance := 0;
  BestPriority := 99;
  for I := 0 to Star.Ships.Count - 1 do
  begin
    Candidate := Star.Ships[I];
    Priority := MercenaryPriority(Source, Candidate, Star, Wars, Revolt);
    if (Priority < 0) or (Priority > BestPriority) then
      Continue;
    Distance := Sqr(Candidate.Position.X - Source.Position.X) + Sqr(Candidate.Position.Y - Source.Position.Y);
    if (Priority = BestPriority) and (Distance >= BestDistance) then
      Continue;
    Best := Candidate;
    BestPriority := Priority;
    BestDistance := Distance;
  end;
  Args[0].SetDword(PtrUInt(Best));
end;

procedure RegisterFactionImports(const RanksPath, CampaignPath: WideString);
begin
  RegisterNativeScriptFunction(RanksPath, 'int,ProtFactionChained', @Chained);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtFactionInit', @FactionInit);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtFactionRefresh', @Refresh);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtFactionWar', @FactionWar);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtGuestSet,dword', @GuestSet);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtKCSet,dword', @KCSet);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtStarCount,dword', @StarCount);
  RegisterNativeScriptFunction(RanksPath, 'int,ProtStarPresence,dword', @StarPresence);
  RegisterNativeScriptFunction(CampaignPath, 'int,ProtMercPick,dword,dword,int,int', @MercPick);
  RegisterNativeScriptFunction(CampaignPath, 'int,ProtX28', @X28);
end;

end.
