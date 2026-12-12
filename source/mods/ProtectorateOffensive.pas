unit ProtectorateOffensive;

{$I GameOptions.inc}

interface

procedure RegisterOffensiveImports(const Path: WideString);
procedure ForgetOffensive(Group: TObject);
procedure ResetOffensives;
function CoalitionGroupCount: Integer;
function IsProtectorateGroup(Group: TObject): Boolean;

implementation

uses
  Classes, SysUtils, Math, EC_Expression, GameObjectRegistry, GameScriptLibrary, NativeScriptLibrary,
  aGalaxy, aGalaxyStruct, aGroup, aShip, aPlayer, GR_Main, ProtectorateNative, ProtectorateFaction;

const
  // The original DLL tags the saved generation seed, without adding fields.
  OffensiveSeed = $50524F54;

type
  TPending = record
    Token: Integer;
    Group: TGroup;
  end;
var
  Active: Boolean;
  Pending: array of TPending;
  NextToken: Integer;

procedure ForgetOffensive(Group: TObject);
var
  I: Integer;
begin
  for I := High(Pending) downto 0 do
    if Pending[I].Group = Group then
    begin
      Pending[I] := Pending[High(Pending)];
      SetLength(Pending, Length(Pending) - 1);
      Exit;
    end;
end;

procedure ResetOffensives;
begin
  Active := False;
  Pending := nil;
end;

function IsProtectorateGroup(Group: TObject): Boolean;
begin
  Result := Active and (TGroup(Group).GenerationSeed = OffensiveSeed);
end;

function GroupCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  if Active and (Galaxy <> nil) then
    for I := 0 to Galaxy.LiberationGroups.Count - 1 do
      if IsProtectorateGroup(Galaxy.LiberationGroups[I]) then
        Inc(Result);
end;

function CoalitionGroupCount: Integer;
begin
  Result := Galaxy.LiberationGroups.Count - GroupCount;
end;

procedure OffInit(Args: array of TVarEC; Code: TCodeEC);
const
  SuppressCoalitionAnnouncement = 1;
  SeparateLastStandQuota = 2;
  SeparateNormalQuota = 4;
begin
  Active := True;
  Args[0].SetInt(SuppressCoalitionAnnouncement or SeparateLastStandQuota or SeparateNormalQuota);
end;

procedure TruceSweep(Args: array of TVarEC; Code: TCodeEC);
var
  I, J, Total: Integer;
  Group: TGroup;
  Target: TStar;
  Side: TStarFaction;
  Ship, Player: TShip;
  function Ours(S: TShip): Boolean;
  begin
    Result := (S = Player) or ProtectorateShip(S) or ((Player <> nil) and (S.PartnerShip = Player));
  end;
  function Opponent(S: TShip): Boolean;
  begin
    if Side = sfPirates then
      Result := S.TypeId = stPirate
    else
      Result := (S.OwnerId in [oiMaloc..oiGaal]) and not (S.CurrentStanding in [ssPiratePassive..ssPirateMilitary]);
    Result := Result and not Ours(S);
  end;
begin
  Args[0].SetInt(-1);
  if Galaxy = nil then
    Exit;
  Player := GetPlayer;
  if Args[1].GetInt = 1 then
    Side := sfPirates
  else
    Side := sfCoalition;
  Total := 0;
  if Galaxy.LiberationGroups <> nil then
    for I := Galaxy.LiberationGroups.Count - 1 downto 0 do
    begin
      Group := Galaxy.LiberationGroups[I];
      if Group = nil then
        Continue;
      Target := Group.TargetStar;
      J := High(Group.Route);
      if (J >= 0) and (Group.Route[J].Kind = soJump) and (Group.Route[J].Target is TStar) then
        Target := TStar(Group.Route[J].Target);
      if Target = nil then
        Continue;
      if Group.GenerationSeed = OffensiveSeed then
      begin
        if TerritoryContains(Target.Id) or (Target.ControlFaction <> Side) then
          Continue;
      end
      else if (Args[1].GetInt <> 0) or not TerritoryContains(Target.Id) then
        Continue;
      Group.Disband;
      Inc(Total, 1000);
    end;
  for I := 0 to Galaxy.Stars.Count - 1 do
  begin
    Target := Galaxy.Stars[I];
    for J := 0 to Target.Ships.Count - 1 do
    begin
      Ship := Target.Ships[J];
      if (Ship <> nil) and (Ship.EnemyShip <> nil)
          and ((Ours(Ship) and Opponent(Ship.EnemyShip)) or (Opponent(Ship) and Ours(Ship.EnemyShip))) then
      begin
        Ship.EnemyShip := nil;
        Inc(Total);
      end;
    end;
  end;
  Args[0].SetInt(Total);
end;

procedure GroupInfo(Args: array of TVarEC; Code: TCodeEC);
var
  I, J, Index, Field, Total, Deadline: Integer;
  Group: TGroup;
  First, Last: TStar;
begin
  Args[0].SetInt(0);
  if (Galaxy = nil) or (Galaxy.LiberationGroups = nil) then
    Exit;
  Index := Args[1].GetInt;
  Field := Args[2].GetInt;
  Total := 0;
  for I := 0 to Galaxy.LiberationGroups.Count - 1 do
  begin
    Group := Galaxy.LiberationGroups[I];
    if (Group = nil) or (Group.GenerationSeed = OffensiveSeed) then
      Continue;
    if (Field <> 0) and (Total = Index) then
    begin
      First := nil;
      Last := nil;
      Deadline := 0;
      for J := 0 to High(Group.Route) do
        with Group.Route[J] do
        begin
          if (Kind = soJump) and (Target is TStar) then
          begin
            if First = nil then
              First := TStar(Target);
            Last := TStar(Target);
          end;
          if WaitMode = GroupWaitUntilTurn then
            Deadline := Max(Deadline, WaitUntilTurn);
        end;
      if First = Last then
        First := Group.AssemblyStar;
      if Last = nil then
        Last := Group.TargetStar;
      case Field of
        1: if Last <> nil then Args[0].SetInt(Last.Id);
        2: if First <> nil then Args[0].SetInt(First.Id);
        3: Args[0].SetInt(Deadline);
        4: Args[0].SetInt(Group.Ships.Count);
        5: Args[0].SetInt(Group.CreatedTurn);
      end;
      Exit;
    end;
    Inc(Total);
  end;
  if Field = 0 then
    Args[0].SetInt(Total);
end;

procedure OffCount(Args: array of TVarEC; Code: TCodeEC);
begin
  Args[0].SetInt(GroupCount);
end;

function Checked(Value: PtrUInt; Expected: TClass): TObject;
begin
  Result := TObject(Value);
  if (Result <> nil) and (not IsLiveGameObject(Result) or not Result.InheritsFrom(Expected)) then
    raise EScriptImportError.Create('Invalid object handle (expected ' + UnicodeString(Expected.ClassName) + ')');
end;

procedure OffNew(Args: array of TVarEC; Code: TCodeEC);
var
  Destination, Assembly: TStar;
  Group: TGroup;
  Index: Integer;
begin
  Args[0].SetInt(0);
  Destination := TStar(Checked(Args[1].GetDword, TStar));
  Assembly := TStar(Checked(Args[2].GetDword, TStar));
  if not Active or (Galaxy = nil) or (Destination = nil) or (Assembly = nil) or (Destination = Assembly) then
    Exit;
  // The script stores this temporary handle in an int. Never truncate a
  // pointer on 64-bit targets. A successful start consumes the handle.
  if NextToken = High(Integer) then
    raise EScriptImportError.Create(UnicodeString('Offensive handle space exhausted'));
  Inc(NextToken);
  Index := Length(Pending);
  SetLength(Pending, Index + 1);
  Group := TGroup.Create;
  Group.GenerationSeed := OffensiveSeed;
  Group.TargetStar := Destination;
  Group.AssemblyStar := Assembly;
  Galaxy.LiberationGroups.Add(Group);
  Pending[Index].Token := NextToken;
  Pending[Index].Group := Group;
  Args[0].SetInt(NextToken);
end;

function FindPending(Token: Integer; Consume: Boolean): TGroup;
var
  I: Integer;
begin
  Result := nil;
  if not Active or (Galaxy = nil) then
    Exit;
  for I := 0 to High(Pending) do
    if Pending[I].Token = Token then
    begin
      Result := Pending[I].Group;
      if (Galaxy.LiberationGroups.IndexOf(Result) < 0) or not IsProtectorateGroup(Result) then
        Result := nil;
      if Consume or (Result = nil) then
      begin
        Pending[I] := Pending[High(Pending)];
        SetLength(Pending, Length(Pending) - 1);
      end;
      Exit;
    end;
end;

procedure OffAdd(Args: array of TVarEC; Code: TCodeEC);
var
  Group: TGroup;
  Ship: TShip;
begin
  Args[0].SetInt(0);
  Group := FindPending(Args[1].GetInt, False);
  Ship := TShip(Checked(Args[2].GetDword, TShip));
  if (Group = nil) or (Ship = nil) or (Ship.TypeId <> stWarrior) or (Ship.LiberationGroup <> nil)
      or Ship.InHyperspace or (Ship.DockedTo <> nil) or (Ship.CurrentStar = nil) then
    Exit;
  if (Ship.CurrentPlanet <> nil) and (Ship.CurrentStar.Ships.IndexOf(Ship) < 0) then
    Ship.CurrentStar.Ships.Add(Ship);
  Group.AddShip(Ship);
  Args[0].SetInt(1);
end;

procedure OffStart(Args: array of TVarEC; Code: TCodeEC);
var
  Group: TGroup;
  Wait, I: Integer;
begin
  Args[0].SetInt(0);
  Group := FindPending(Args[1].GetInt, True);
  if Group = nil then
    Exit;
  if Group.Ships.Count = 0 then
  begin
    Group.Disband;
    Exit;
  end;
  // BuildLiberationOrders disbands the group on failure.
  if not Group.BuildLiberationOrders then
    Exit;
  Wait := Args[2].GetInt;
  if Wait < 0 then
    for I := 0 to High(Group.Route) do
      Group.Route[I] := Group.Route[High(Group.Route)]
  else
  begin
    Group.Route[1] := Group.Route[0];
    Group.Route[2].WaitUntilTurn := Galaxy.CurrentTurn + Max(1, Wait);
    Group.Route[2].WaitMode := GroupWaitAssembly;
  end;
  Args[0].SetInt(1);
end;

procedure OffShips(Args: array of TVarEC; Code: TCodeEC);
var
  Group: TGroup;
  Target: TStar;
  I, Count: Integer;
  Id: Int64;
begin
  Id := Args[1].GetInt;
  Count := -Ord(Id >= 0);
  if Active and (Galaxy <> nil) then
    for I := Galaxy.LiberationGroups.Count - 1 downto 0 do
    begin
      Group := Galaxy.LiberationGroups[I];
      if not IsProtectorateGroup(Group) then
        Continue;
      Target := nil;
      if (Length(Group.Route) > 0) and (Group.Route[High(Group.Route)].Kind = soJump) then
        Target := TStar(Group.Route[High(Group.Route)].Target)
      else if Id < 0 then
        Target := Group.TargetStar;
      if (Target = nil) or (Target.Id <> Abs(Id)) then
        Continue;
      if Id < 0 then
      begin
        Group.Disband;
        Inc(Count);
      end
      else
        Count := Max(Count, 0) + Group.Ships.Count;
    end;
  Args[0].SetInt(Count);
end;

procedure RegisterOffensiveImports(const Path: WideString);
begin
  RegisterNativeScriptFunction(Path, 'int,ProtTruceSweep,int', @TruceSweep);
  RegisterNativeScriptFunction(Path, 'int,ProtGroupInfo,int,int', @GroupInfo);
  RegisterNativeScriptFunction(Path, 'int,ProtOffInit', @OffInit);
  RegisterNativeScriptFunction(Path, 'int,ProtOffNew,dword,dword', @OffNew);
  RegisterNativeScriptFunction(Path, 'int,ProtOffAdd,int,dword', @OffAdd);
  RegisterNativeScriptFunction(Path, 'int,ProtOffStart,int,int', @OffStart);
  RegisterNativeScriptFunction(Path, 'int,ProtOffShips,int', @OffShips);
  RegisterNativeScriptFunction(Path, 'int,ProtOffCount', @OffCount);
end;

end.
