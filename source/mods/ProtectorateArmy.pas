unit ProtectorateArmy;

{$I GameOptions.inc}

interface

procedure RegisterArmyImports(const Path: WideString);
procedure ResetArmy;
function RestoreHomeWarrior(Ship: TObject): Boolean;

implementation

uses
  Math, SysUtils, EC_Expression, GameObjectRegistry, GameScriptLibrary, NativeScriptLibrary,
  aGalaxy, aGalaxyStruct, aPlanet, aShip, ProtectorateFaction, ProtectorateNative;

type
  TArmyEntry = record
    Star: TStar;
    Base, Quota, Assigned, Distance: Integer;
  end;

var
  Plan: array[0..255] of TArmyEntry;
  Count: Integer;

procedure ResetArmy;
begin
  Count := 0;
end;

function DistanceKey(const Entry: TArmyEntry): Integer;
begin
  if Entry.Distance < 0 then
    Exit(High(Integer));
  Result := Entry.Distance;
end;

function Before(const A, B: TArmyEntry): Boolean;
var
  EmptyA, EmptyB: Boolean;
begin
  EmptyA := (A.Assigned = 0) and (A.Quota > 0);
  EmptyB := (B.Assigned = 0) and (B.Quota > 0);
  if EmptyA <> EmptyB then
    Exit(EmptyA);
  Result := DistanceKey(A) < DistanceKey(B);
end;

function Warriors(Planet: TPlanet): Integer;
begin
  if Planet.Warriors = nil then
    Exit(0);
  Result := Planet.Warriors.Count;
end;

function FrontDistance(Star: TStar): Integer;
var
  J: Integer;
  Other: TStar;
begin
  Result := -1;
  if Star = nil then
    Exit;
  // StarDistances is already in ascending order. Sector 20 is excluded.
  for J := 0 to High(Star.StarDistances) do
  begin
    Other := Star.StarDistances[J].Star;
    if (Other = nil) or (Other = Star) or ((Other.Constellation <> nil) and (Other.Constellation.Id = 20))
        or TerritoryContains(Other.Id) then
      Continue;
    Exit(Star.StarDistances[J].Distance);
  end;
end;

procedure FrontDist(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
begin
  Star := TStar(Args[1].GetDword);
  if (Star <> nil) and (not IsLiveGameObject(Star) or not (TObject(Star) is TStar)) then
    raise EScriptImportError.Create(UnicodeString('Invalid object handle (expected TStar)'));
  Args[0].SetInt(FrontDistance(Star));
end;

procedure ArmyPlan(Args: array of TVarEC; Code: TCodeEC);
var
  I, J, Size, Base, MaxDistance, Front, Delta, Quota: Integer;
  Entry: TArmyEntry;
  Star: TStar;
  Planet: TPlanet;
begin
  ResetArmy;
  MaxDistance := 0;
  Front := Args[3].GetInt;
  if Galaxy <> nil then
    for I := 0 to Galaxy.Stars.Count - 1 do
    begin
      Star := Galaxy.Stars[I];
      if not TerritoryContains(Star.Id) then
        Continue;
      Entry.Star := Star;
      Entry.Distance := FrontDistance(Star);
      Entry.Assigned := 0;
      Entry.Base := 0;
      MaxDistance := Max(MaxDistance, Entry.Distance);
      for J := 0 to Star.Planets.Count - 1 do
      begin
        Planet := Star.Planets[J];
        if not (Planet.OwnerId in [oiMaloc..oiGaal]) then
          Continue;
        Size := 1 + Ord(Planet.Radius > 60) + Ord(Planet.Radius > 80);
        Base := Size * Args[1].GetInt;
        case Args[2].GetInt of
          0: if Base >= 2 then Dec(Base);
          2: Inc(Base);
        end;
        Inc(Entry.Base, Base);
        Inc(Entry.Assigned, Warriors(Planet));
      end;
      Entry.Quota := 0;
      Plan[Count] := Entry;
      Inc(Count);
      if Count = Length(Plan) then
        Break;
    end;

  // The outermost systems receive the full allocation. Scale interior
  // systems down to a single defender, with integer rounding as in the DLL.
  Delta := MaxDistance - Front;
  for I := 0 to Count - 1 do
  begin
    Entry := Plan[I];
    Quota := Min(Entry.Base * Args[4].GetInt, Args[5].GetInt);
    if (Entry.Base > 0) and (Quota > 0) then
    begin
      if (Entry.Distance > Max(-1, Front)) and (Delta > 0) then
        Dec(Quota, ((Entry.Distance - Front) * (Quota - 1) + Delta div 2) div Delta);
      Entry.Quota := Max(1, Quota);
    end;
    J := I;
    while (J > 0) and Before(Entry, Plan[J - 1]) do
    begin
      Plan[J] := Plan[J - 1];
      Dec(J);
    end;
    Plan[J] := Entry;
  end;
  Args[0].SetInt(Count);
end;

function Valid(Index: Integer): Boolean;
begin
  Result := (Index >= 0) and (Index < Count);
end;

procedure PlanStar(Args: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  I := Args[1].GetInt;
  Args[0].SetDword(0);
  if Valid(I) then
    Args[0].SetDword(PtrUInt(Plan[I].Star));
end;

procedure PlanPlanet(Args: array of TVarEC; Code: TCodeEC);
var
  Star: TStar;
  Planet: TPlanet;
  I, Best: Integer;
begin
  Args[0].SetDword(0);
  if not Valid(Args[1].GetInt) then
    Exit;
  Star := Plan[Args[1].GetInt].Star;
  Best := High(Integer);
  for I := 0 to Star.Planets.Count - 1 do
  begin
    Planet := Star.Planets[I];
    if (Planet.OwnerId in [oiMaloc..oiGaal]) and (Warriors(Planet) < Best) then
    begin
      Best := Warriors(Planet);
      Args[0].SetDword(PtrUInt(Planet));
    end;
  end;
end;

procedure PlanInfo(Args: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  I := Args[1].GetInt;
  if not Valid(I) then
    Args[0].SetInt(-1)
  else
    case Args[2].GetInt of
      0: Args[0].SetInt(Plan[I].Base);
      1: Args[0].SetInt(Plan[I].Quota);
      2: Args[0].SetInt(Plan[I].Assigned);
    else
      Args[0].SetInt(Plan[I].Distance);
    end;
end;

procedure PlanNeed(Args: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  I := Args[1].GetInt;
  Args[0].SetInt(0);
  if Valid(I) then
    Args[0].SetInt(Plan[I].Quota - Plan[I].Assigned);
end;

procedure PlanAdjust(Args: array of TVarEC; Code: TCodeEC);
var
  I: Integer;
begin
  I := Args[1].GetInt;
  Args[0].SetInt(0);
  if Valid(I) then
  begin
    Inc(Plan[I].Assigned, Args[2].GetInt);
    Args[0].SetInt(Plan[I].Assigned);
  end;
end;

procedure PlanDestination(Args: array of TVarEC; Code: TCodeEC);
var
  I, Source: Integer;
begin
  Args[0].SetInt(-1);
  Source := Args[1].GetInt;
  if not Valid(Source) then
    Exit;
  for I := 0 to Count - 1 do
    if (I <> Source) and (Plan[I].Quota > Plan[I].Assigned)
        and ((Plan[I].Assigned = 0) or (DistanceKey(Plan[I]) < DistanceKey(Plan[Source]))) then
    begin
      Args[0].SetInt(I);
      Exit;
    end;
end;

function CheckedShip(Token: PtrUInt): TShip;
begin
  Result := TShip(Token);
  if (Result <> nil) and (not IsLiveGameObject(Result) or not (TObject(Result) is TShip)) then
    raise EScriptImportError.Create(UnicodeString('Invalid object handle (expected TShip)'));
end;

procedure ArmyFree(Args: array of TVarEC; Code: TCodeEC);
var
  Ship: TShip;
begin
  Ship := CheckedShip(Args[1].GetDword);
  Args[0].SetInt(Ord((Ship <> nil) and not Ship.InHyperspace and (Ship.LiberationGroup = nil)));
end;

function RestoreHomeWarrior(Ship: TObject): Boolean;
var
  S: TShip;
  Home: TPlanet;
begin
  Result := False;
  S := TShip(Ship);
  if (S = nil) or (S.TypeId <> stWarrior) or S.InHyperspace or (S.LiberationGroup <> nil) then
    Exit;
  Home := S.HomePlanet;
  if (Home = nil) or (Home.CurrentStar = nil) or ((S.CurrentStar = Home.CurrentStar) and (S.CurrentPlanet = Home))
      or ((S.CurrentStar <> nil) and (S.CurrentStar.Ships.IndexOf(S) >= 0))
      or ((S.CurrentPlanet <> nil) and (S.CurrentPlanet.CurrentStar <> nil) and (S.CurrentPlanet.CurrentStar.Ships.IndexOf(S) >= 0)) then
    Exit;
  S.CurrentStar := Home.CurrentStar;
  S.CurrentPlanet := Home;
  S.DockedTo := nil;
  Result := True;
end;

procedure ArmyLand(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(Ord(RestoreHomeWarrior(CheckedShip(Args[1].GetDword))));
end;

procedure ArmyStray(Args: array of TVarEC; Code: TCodeEC);
var
  I, J, N: Integer;
  Planet: TPlanet;
begin
  N := Args[1].GetInt;
  Args[0].SetDword(0);
  if (N < 0) or (Galaxy = nil) then
    Exit;
  for I := 0 to Galaxy.Planets.Count - 1 do
  begin
    Planet := Galaxy.Planets[I];
    if Pos('Protectorate', Planet.CustomFaction) > 0 then
      Continue;
    for J := 0 to Warriors(Planet) - 1 do
      if ProtectorateShip(Planet.Warriors[J]) then
      begin
        if N = 0 then
        begin
          Args[0].SetDword(PtrUInt(Planet.Warriors[J]));
          Exit;
        end;
        Dec(N);
      end;
  end;
end;

procedure RegisterArmyImports(const Path: WideString);
begin
  RegisterNativeScriptFunction(Path, 'int,ProtFrontDist,dword', @FrontDist);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyPlan,int,int,int,int,int', @ArmyPlan);
  RegisterNativeScriptFunction(Path, 'dword,ProtArmyPlanStar,int', @PlanStar);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyPlanInfo,int,int', @PlanInfo);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyPlanNeed,int', @PlanNeed);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyPlanAdj,int,int', @PlanAdjust);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyPlanDest,int', @PlanDestination);
  RegisterNativeScriptFunction(Path, 'dword,ProtArmyPlanPlanet,int', @PlanPlanet);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyFree,dword', @ArmyFree);
  RegisterNativeScriptFunction(Path, 'int,ProtArmyLand,dword', @ArmyLand);
  RegisterNativeScriptFunction(Path, 'dword,ProtArmyStray,int', @ArmyStray);
end;

end.
