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
  aGalaxy, aGalaxyStruct, aGroup, aShip;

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
  RegisterNativeScriptFunction(Path, 'int,ProtOffInit', @OffInit);
  RegisterNativeScriptFunction(Path, 'int,ProtOffNew,dword,dword', @OffNew);
  RegisterNativeScriptFunction(Path, 'int,ProtOffAdd,int,dword', @OffAdd);
  RegisterNativeScriptFunction(Path, 'int,ProtOffStart,int,int', @OffStart);
  RegisterNativeScriptFunction(Path, 'int,ProtOffShips,int', @OffShips);
  RegisterNativeScriptFunction(Path, 'int,ProtOffCount', @OffCount);
end;

end.
