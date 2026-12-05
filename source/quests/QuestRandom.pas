unit QuestRandom;

{$I GameOptions.inc}

interface

threadvar
  ActiveQuestRandomState: PCardinal;

function NextQuestRandom: Double; overload;
function NextQuestRandom(Limit: Int64): Int64; overload;

implementation

uses
  aMyFunction;

function NextQuestRandom: Double;
begin
  if ActiveQuestRandomState = nil then
    Result := System.Random
  else
    Result := AdvanceRandomSeed(ActiveQuestRandomState^) / 4294967296.0;
end;

function NextQuestRandom(Limit: Int64): Int64;
var
  Value: Cardinal;
begin
  if ActiveQuestRandomState = nil then
    Exit(System.Random(Limit));
  Value := AdvanceRandomSeed(ActiveQuestRandomState^);
  if Limit = 0 then
    Exit(0);
  Result := Value mod Abs(Limit);
end;

end.
