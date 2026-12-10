program NativeScriptImports;

uses
  cthreads,
  SysUtils,
  EC_BlockPar,
  EC_Data,
  EC_Expression,
  GameObjectRegistry,
  GameScriptLibrary,
  Globals,
  GR_Main,
  aGalaxy,
  aItem,
  aMyFunction,
  aPacket,
  aPlanet,
  aPlayer,
  aScript,
  aShip,
  ShuMercsNative;

const
  RanksPath = 'Mods\ShusRangers\RiseOfTheProtectorate\DATA\Script\ShuMercsHQ_Ranks.dll';
  RenovationPath = 'Mods\ShusRangers\ShuMercs\DATA\Script\ShuMercs_Renovation.dll';
  Imports: array[0..17] of WideString = (
    'ClearRank', 'CountRanks', 'SetRank', 'RemoveRank', 'RankVersion', 'FactionVersion', 'StarDays', 'DropHas', 'DropTake',
    'InitRanks', 'RankImages', 'LoadReset', 'TypeShow', 'PlanetFloor', 'WarInit', 'WarShow', 'WarBar', 'SetEmblem'
  );

var
  ImportVariable: WideString;
  Scope: TVarArrayEC;
  Definitions, Definition: TBlockParEC;
  AssetDefinitions, Bitmaps, ShipIcons, RatingIcons: TBlockParEC;
  Star: TStar;
  Ship: TShip;
  Player: TPlayer;
  Planet: TPlanet;
  OriginalEncodedPlayer: PtrUInt;
  Item, OtherItem: TItem;
  I: Integer;

procedure Check(Condition: Boolean; const Message: string);
begin
  if not Condition then
    raise Exception.Create(Message);
end;

procedure ExpectValue(const Expression: WideString; Expected: Integer);
begin
  ExecuteScriptText('Value = ' + Expression + ';', Scope);
  Check(Scope.GetVarNE('Value').GetInt = Expected, UTF8Encode(Expression));
end;

procedure ExpectImportError(const Script, Fragment: WideString);
begin
  try
    ExecuteScriptText(Script, Scope);
  except
    on E: EScriptImportError do
    begin
      Check(Pos(Fragment, E.Report.OriginalMessage) > 0, E.Message);
      Exit;
    end;
  end;
  raise Exception.Create('Expected EScriptImportError for ' + UTF8Encode(Script));
end;

begin
  InitializeScriptEngine;
  SharedScriptVariables := TVarArrayEC.Create;
  Scope := TVarArrayEC.Create;
  GameDataConfig := TBlockParEC.Create;
  Definitions := GameDataConfig.AddChildBlock('ScriptLibs');
  // Use the real ship class and only initialize the list these imports access.
  // Full ship destruction requires an active galaxy.
  Ship := TShip(TShip.NewInstance);
  Ship.GuaranteedDeathDropItems := TObjectList.Create;
  Star := TStar.Create;
  Item := TItem.Create;
  OtherItem := TItem.Create;
  Player := TPlayer(TPlayer.NewInstance);
  Planet := TPlanet(TPlanet.NewInstance);
  OriginalEncodedPlayer := EncodedPlayer;
  EncodedPlayer := PtrUInt(Player) xor $B1CD15D3;
  try
    Scope.Add('Value', vkInt);
    Scope.Add('Star', vkDword).SetDword(PtrUInt(Star));
    Scope.Add('Ship', vkDword).SetDword(PtrUInt(Ship));
    Scope.Add('Item', vkDword).SetDword(PtrUInt(Item));
    Scope.Add('OtherItem', vkDword).SetDword(PtrUInt(OtherItem));
    Scope.Add('Planet', vkDword).SetDword(PtrUInt(Planet));
    for ImportVariable in Imports do
      Scope.Add(ImportVariable, vkEmpty);
    Definition := Definitions.AddChildBlock('ShuMercsHQRanks');
    Definition.AddParam('Path', RanksPath);
    Definition.AddParam('RankVersionAlias', 'int,ProtRanksVersion');
    Definition.AddParam('InvalidCountSignature', 'int,ProtRanksClear,int');
    Definition.AddParam('InvalidTypeSignature', 'int,ProtRanksSet,int,float');
    Definition := Definitions.AddChildBlock('ShuMercsRenDll');
    Definition.AddParam('Path', RenovationPath);
    Definition.AddParam('RenStarDays', 'int,RenStarDays,dword');
    Definition.AddParam('RenDropHas', 'int,RenDropHas,dword,dword');
    Definition.AddParam('RenDropTake', 'int,RenDropTake,dword,dword');
    Definition.AddParam('RenLoadReset', 'int,RenLoadReset,int');
    Definition.AddParam('RenTypeShow', 'int,RenTypeShow,int,str,str');
    Definition.AddParam('RenPlanetFloor', 'int,RenPlanetFloor,dword');
    Definition := Definitions.AddChildBlock('DifferentMod');
    Definition.AddParam('Path', 'Mods\DifferentMod\ShuMercs_Renovation.dll');

    ExecuteScriptText(
        'ClearRank = ImportedFunction("ShuMercsHQRanks", "ProtRanksClear");'
        + 'CountRanks = ImportedFunction("ShuMercsHQRanks", "ProtRanksCount");'
        + 'SetRank = ImportedFunction("ShuMercsHQRanks", "ProtRanksSet");'
        + 'RemoveRank = ImportedFunction("ShuMercsHQRanks", "ProtRanksRemove");'
        + 'RankVersion = ImportedFunction("ShuMercsHQRanks", "RankVersionAlias");'
        + 'FactionVersion = ImportedFunction("ShuMercsHQRanks", "ProtFactionVersion");'
        + 'StarDays = ImportedFunction("ShuMercsRenDll", "RenStarDays");'
        + 'DropHas = ImportedFunction("ShuMercsRenDll", "RenDropHas");'
        + 'DropTake = ImportedFunction("ShuMercsRenDll", "RenDropTake");'
        + 'InitRanks = ImportedFunction("ShuMercsHQRanks", "ProtRanksInit");'
        + 'RankImages = ImportedFunction("ShuMercsHQRanks", "ProtRanksImages");'
        + 'WarInit = ImportedFunction("ShuMercsHQRanks", "ProtWarBarInit");'
        + 'WarShow = ImportedFunction("ShuMercsHQRanks", "ProtWarBarShow");'
        + 'WarBar = ImportedFunction("ShuMercsHQRanks", "ProtWarBar");'
        + 'SetEmblem = ImportedFunction("ShuMercsHQRanks", "ProtPlayerEmblem");'
        + 'LoadReset = ImportedFunction("ShuMercsRenDll", "RenLoadReset");'
        + 'TypeShow = ImportedFunction("ShuMercsRenDll", "RenTypeShow");'
        + 'PlanetFloor = ImportedFunction("ShuMercsRenDll", "RenPlanetFloor");',
        Scope);

    ExpectValue('RankVersion()', 7);
    ExpectValue('FactionVersion()', 4);
    ExpectValue('ClearRank()', 1);
    for I := 0 to 511 do
      ExpectValue('SetRank(' + IntToStr(I) + ', 5)', 1);
    ExpectValue('CountRanks()', 512);
    ExpectValue('SetRank(512, 5)', 0);
    ExpectValue('SetRank(0, 8)', 1);
    ExpectValue('RemoveRank(0)', 1);
    ExpectValue('RemoveRank(0)', 0);
    ExpectValue('SetRank(512, 5)', 1);
    ExpectValue('CountRanks()', 512);
    Check(ProtectorateRankTextKey(512, 'Name') = '', 'Ranks must be inactive before initialization');
    ExpectValue('InitRanks()', 1); // Missing assets must leave normal images available.
    ExpectValue('RankImages()', 0);
    Check(ProtectorateRankTextKey(512, 'Name') = 'RankProtectorate.Advisor.Name', 'Rank name lookup');
    Check(ProtectorateRankTextKey(512, 'Name', True) = 'RankProtectorate.Commander.Name', 'Next rank name lookup');
    ExpectValue('SetRank(512, 100)', 1);
    Check(IsProtectorateHead(512), 'Rank must clamp to Head');
    Check(ProtectorateRankImage(512, 'FormShip2') = '', 'Missing image should leave the usual rank image');
    ExpectValue('ClearRank()', 1);
    ExpectValue('SetRank(512, -4)', 1);
    Check(ProtectorateRankTextKey(512, 'Name') = 'RankProtectorate.Trainee.Name', 'Rank must clamp to Trainee');
    ResetShuMercsNative;
    ExpectValue('CountRanks()', 0);
    AssetDefinitions := TBlockParEC.Create;
    CacheDataRoot := TDataEC.Create;
    Check(InitializePackageCollection, 'Loose package initialization');
    try
      Bitmaps := AssetDefinitions.AddChildBlock('Bm');
      ShipIcons := Bitmaps.AddChildBlock('FormShip2');
      RatingIcons := Bitmaps.AddChildBlock('FormRating2');
      for I := 1 to 9 do
      begin
        // Rank init checks the path and file availability. No graphics are loaded.
        ShipIcons.AddParam('2PtRank' + IntToStr(I), UTF8Decode(ParamStr(0)));
        RatingIcons.AddParam('2PtRank' + IntToStr(I), UTF8Decode(ParamStr(0)));
      end;
      CacheDataRoot.AddMissingFromBlock(AssetDefinitions);
      ExpectValue('InitRanks()', 2);
      ExpectValue('RankImages()', 1);
      ExpectValue('SetRank(512, 8)', 1);
      Check(ProtectorateRankImage(512, 'FormShip2') = 'GI,Bm.FormShip2.2PtRank9', 'Ship rank image');
      Check(ProtectorateRankImage(512, 'FormRating2') = 'GI,Bm.FormRating2.2PtRank9', 'Rating rank image');
    finally
      FreeAndNil(CacheDataRoot);
      AssetDefinitions.Free;
      FinalizePackageCollection;
    end;
    ExpectValue('SetEmblem(Ship, 1)', 1);
    Check(Ship.GetFactionEmblemKey = 'SubFactionPlayerMercsFixedStanding', 'Ship emblem override');
    Check(Ship.GetFactionNameKey <> Ship.GetFactionEmblemKey, 'The logical faction must retain its own key');
    ExpectValue('SetEmblem(Ship, 0)', 1);
    Check(Ship.GetFactionEmblemKey = Ship.GetFactionNameKey, 'Ship emblem restored');

    ExpectValue('WarInit()', -41);
    ExpectValue('WarShow(100, 1)', 0);
    UiStyleConfig := TBlockParEC.Create;
    try
      Definition := UiStyleConfig.AddChildBlock('StarMap').AddChildBlock('Panel').AddChildBlock('Panel');
      Definition.AddChildBlock('ShuMercsHQWarBar').AddChildBlock('Panel').AddChildBlock('StatusBar');
      ExpectValue('WarInit()', 1);
      ExpectValue('WarShow(130, 1)', 1);
      Check(GetProtectorateWarBarProgress = 100, 'War progress caps at 100 percent');
      ExpectValue('WarBar(-2, 1)', 1);
      Check(GetProtectorateWarBarProgress = 0, 'War progress clamps at zero');
      ExpectValue('WarShow(50, 0)', 1);
      Check(GetProtectorateWarBarProgress = -1, 'War progress widget is hidden');
    finally
      FreeAndNil(UiStyleConfig);
    end;

    Star.DaysSincePlayerVisit := 137;
    ExpectValue('StarDays(Star)', 137);
    ExpectValue('StarDays(0)', -1);
    ExpectImportError('Value = StarDays(1);', 'Invalid object handle');
    ExpectImportError('Value = StarDays(Item);', 'Invalid object handle');
    ExpectImportError('Value = StarDays();', 'Wrong argument count');

    Ship.GuaranteedDeathDropItems.Add(Item);
    ExpectValue('DropHas(Ship, Item)', 1);
    ExpectValue('DropHas(Ship, OtherItem)', 0);
    ExpectValue('DropTake(Ship, OtherItem)', 0);
    ExpectValue('DropTake(0, Item)', 0);
    ExpectValue('DropTake(Ship, 0)', 0);
    ExpectValue('DropTake(Ship, Item)', 1);
    Check(IsLiveGameObject(Item), 'RenDropTake freed the item');
    ExpectValue('DropHas(Ship, Item)', 0);
    ExpectValue('DropTake(Ship, Item)', 0);

    Player.Name := 'Test';
    ExpectValue('TypeShow(0, "", "")', 0);
    ExpectValue('TypeShow(1, "Mercenary", "Veteran")', 7);
    Check(Player.GetFullName(' ') = 'Mercenary Test', 'Player full name hook');
    Check(Player.GetCharacterName = 'Veteran', 'Player character hook');
    Check(Player.GetLocalizedTypeName = 'Mercenary', 'Player type hook');
    Check(RenovationPlayerTitle(Ship, False) = '', 'Other ships retain their title');
    ExpectValue('PlanetFloor(0)', 0);
    Planet.CurrentStar := Star;
    Star.Status.CustomFaction := 'TestFaction';
    Check(Planet.RelationToShip(Player) = 0, 'Relation without floor');
    ExpectValue('PlanetFloor(Planet)', 1);
    Check(Planet.RelationToShip(Player) = 30, 'Player gets the floor on the selected planet');
    Check(Planet.RelationToShip(Ship) = 0, 'Planet floor excludes NPCs');
    ExpectValue('LoadReset(0)', 1);
    Check(RenovationPlayerTitle(Player, False) = '', 'Load reset deactivates the title');
    Check(Planet.RelationToShip(Player) = 0, 'Load reset clears the selected planet');
    ExpectValue('PlanetFloor(0)', 1);
    ExpectValue('TypeShow(0, "", "")', 7);

    ExpectImportError('Value = ImportedFunction("ShuMercsRenDll", "RenHQGuard");', 'ShuMercsRenDll.RenHQGuard');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "ProtFactionInit");', 'ShuMercsHQRanks.ProtFactionInit');
    ExpectImportError('Value = ImportedFunction("DifferentMod", "RenStarDays");', 'external DLL execution is disabled');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "InvalidTypeSignature");', 'Native signature type mismatch');
    ExpectImportError('Value = ImportedFunction("ShuMercsHQRanks", "InvalidCountSignature");', 'Native signature argument count mismatch');
    WriteLn('Native script import tests passed');
  finally
    EncodedPlayer := OriginalEncodedPlayer;
    Player.FreeInstance;
    Planet.FreeInstance;
    Ship.GuaranteedDeathDropItems.Extract(Item);
    Ship.GuaranteedDeathDropItems.Free;
    Ship.FreeInstance;
    OtherItem.Free;
    Item.Free;
    Star.Free;
    FreeAndNil(ScriptLibraryCache);
    FreeAndNil(GameDataConfig);
    Scope.Free;
    FreeAndNil(SharedScriptVariables);
    FinalizeScriptEngine;
  end;
end.
