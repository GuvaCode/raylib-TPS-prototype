program tps_prototype;

uses
  Raylib,
  SysUtils,
  ModelEngine,
  Kraft,
  KraftConvert,
  RayMath,
  Math,
  r3d,
  rlTPCamera,
  rlFPCamera,
  playerunit,
  cameraunit,
  zombieUnit,
  ProjectileUnit;

const

  CAMERA_OFFSET_HEIGHT = 1.5;


type
  TMapActor = class(TStaticModelActor)
  public
    constructor Create(AModelPath: string; AParent: TModelEngine);
  end;

var
  CameraInitialized: boolean;

  Engine: TModelEngine;
  MapActor: TMapActor;
  PlayerActor: TPlayerActor;
  Zombie: TZombieActor;

  ShowDebug: boolean = True;
  MouseLook: boolean = True;
  light: TR3D_Light;
  XRayMode: boolean = False;


  function IfThenColor(AValue: boolean; ATrue, AFalse: TColor): TColor;
  begin
    if AValue then
      Result := ATrue
    else
      Result := AFalse;
  end;

  function IfThenStr(AValue: boolean; ATrue, AFalse: string): string;
  begin
    if AValue then
      Result := ATrue
    else
      Result := AFalse;
  end;

  { TMapActor }

  constructor TMapActor.Create(AModelPath: string; AParent: TModelEngine);
  var
    MapSize: TVector3;
  begin
    MapSize := Vector3Create(1.0, 1.0, 1.0);
    inherited Create(AModelPath, AParent, kstMesh, MapSize);

    if Assigned(Shape) then
    begin
      Shape.Friction := 10.0;
      Shape.Restitution := 0.0;
      Shape.Density := 10;
    end;

    Name := 'Map';
    Position := Vector3Create(0, -0.5, 0);
    Self.CamLayer := R3D_LAYER_01;
  end;

  { Основные функции }

  procedure InitR3D;
  begin
    R3D_Init(GETSCREENWIDTH, GETSCREENHEIGHT);

    R3D_ENVIRONMENT_SET('bloom.mode', R3D_BLOOM_MIX);
    R3D_ENVIRONMENT_SET('ssgi.intensity', 8.0);
    R3D_ENVIRONMENT_SET('ssao.enabled', True);
    R3D_ENVIRONMENT_SET('background.color', GRAY);
    R3D_ENVIRONMENT_SET('ambient.color', GRAY);

    R3D_ENVIRONMENT_SET('tonemap.mode', R3D_TONEMAP_AGX);
    R3D_ENVIRONMENT_SET('tonemap.exposure', 0.75);

    R3D_SetTextureFilter(TEXTURE_FILTER_ANISOTROPIC_8X);

    light := R3D_CreateLight(R3D_LIGHT_DIR);
    R3D_SetLightDirection(light, Vector3Create(-1.0, -1.0, -1.0));

    R3D_SetLightRange(light, 10.0);
    R3D_EnableLight(light);
    R3D_EnableLight(light);
    R3D_SetLightRange(light, 16.0);

    R3D_EnableShadow(light);

  end;

  procedure InitGame;
  var
    MapPath, PlayerPath, ZombiePath: string;
    PlayerPos: TVector3;
    i: integer;
  begin
    InitWindow(GETSCREENWIDTH, GETSCREENHEIGHT, 'Player Movement with Camera Switch');
    SetTargetFps(60);
    InitR3D;


    MapPath := 'map.glb';


    PlayerPath := 'Characters_Shaun.glb';
    ZombiePath := 'Zombie_Basic.gltf';

    Engine := TModelEngine.Create;
    Engine.Physics.Gravity.y := -9.81;
    Engine.Physics.LinearSlop := 0.02;
    Engine.Physics.PenetrationSlop := 0.02;
    Engine.Physics.ContactBaumgarte := 0.5;

    MapActor := TMapActor.Create(MapPath, Engine);
    MapActor.Name := 'Map';

    PlayerActor := TPlayerActor.Create(PlayerPath, Engine, Vector3Create(0.4, 0.65, 0.0));

    PlayerActor.ModelOffset := Vector3Create(0.0, -0.65, 0.0);
    PlayerActor.Position := Vector3Create(0, 2.0, 0);
    PlayerActor.Tint := WHITE;
    PlayerActor.Name := 'Player';

    // Устанавливаем имена анимаций
    PlayerActor.SetAnimationNames(
      'Idle',
      'Walk',
      'Run',
      'Jump_Idle',
      'HitReact', 'Death'
      );

    //Player := TPlayerActor.Create('SMG.gltf', Engine, Vector3Create(0.5, 1.0, 0.5));

    // Подбирайте FWeaponOffset, пока пистолет не ляжет идеально в ладонь!
    PlayerActor.InitWeapon(
      'SMG.gltf',
      'LowerArm.L',
      // Убедитесь, что это имя есть в выводе PrintSkeletonBones
      Vector3Create(0.0, 0.050, 0.4),
      // Сдвиг в ладонь, Меняйте эти значения для подгонки позиции
      Vector3Create(-90.0, -90.0,
      0.0)    // Меняйте эти значения для подгонки поворота (в градусах)
      );

    // Раскомментируйте следующую строку один раз, чтобы увидеть список костей в консоли,
    // если сомневаетесь в имени кости.
    //PlayerActor.PrintSkeletonBones;


   {
  if PlayerActor.AnimationsLoaded then
  begin
    WriteLn('=== Available Animations ===');
    for i := 0 to PlayerActor.GetAnimationCount - 1 do
      WriteLn('  [', i, '] ', PlayerActor.GetAnimationName(i));
    WriteLn('=============================');
  end;
 }
    // Создаем зомби
    Zombie := TZombieActor.Create(ZombiePath, Engine, Vector3Create(0.4, 0.65, 0.0));
    Zombie.ModelOffset := Vector3Create(0.0, -0.65, 0.0);
    Zombie.Position := Vector3Create(25, 2.0, 15);
    Zombie.Tint := RED;

    Zombie.SetStats(100.0, 10.0, 2.0, 15.0, 3.0);
    Zombie.SetTarget(PlayerActor);


    Zombie := TZombieActor.Create(ZombiePath, Engine, Vector3Create(0.4, 0.65, 2.0));
    Zombie.ModelOffset := Vector3Create(0.0, -0.65, 0.0);
    Zombie.Position := Vector3Create(-15, 2.0, -25);
    Zombie.Tint := RED;

    Zombie.SetStats(100.0, 10.0, 2.0, 15.0, 3.0);
    Zombie.SetTarget(PlayerActor);




 {
  if Zombie.AnimationsLoaded then
  begin
    WriteLn('=== Zombie Animations ===');
    for i := 0 to Zombie.GetAnimationCount - 1 do
      WriteLn('  [', i, '] ', Zombie.GetAnimationName(i));
    WriteLn('===========================');
  end;
   }
    // Инициализация TP камеры
    PlayerPos := PlayerActor.Position + Vector3Create(0, CAMERA_OFFSET_HEIGHT, 0);
    TPCameraInit(TP_Camera, 45.0, PlayerPos);
    TP_Camera.CameraPullbackDistance := 5.0;
    TP_Camera.MinimumViewY := -85.0;
    TP_Camera.MaximumViewY := 10.0;
    TP_Camera.MoveSpeed := Vector3Create(0, 0, 0);
    TP_Camera.MouseSensitivity := 600;
    TP_Camera.SmoothFollow := True;
    TP_Camera.SmoothSpeed := 6.0;
    TP_Camera.ViewAngles.y := -15 * DEG2RAD;
    TPCameraSetFarPlane(TP_Camera, 50.0);
    TPCameraSetNearPlane(TP_Camera, 0.1);
    TPCameraSetCullMask(TP_Camera, R3D_LAYER_ALL);

    // Инициализация FP камеры
    PlayerPos := PlayerActor.Position;
    FPCameraInit(FP_Camera, 60.0, PlayerPos, 1.5, 0.0);
    FP_Camera.MoveSpeed := Vector3Create(5, 5, 5);
    FP_Camera.MinimumViewY := -89.0;
    FP_Camera.MaximumViewY := 89.0;
    FPCameraSetFarPlane(FP_Camera, 50.0);
    FPCameraSetNearPlane(FP_Camera, 0.1);
    FPCameraSetCullMask(FP_Camera, R3D_LAYER_ALL);

    CurrentCameraMode := 0;
    CameraInitialized := True;

    MouseLook := True;
    TPCameraUseMouse(TP_Camera, True, -1);
    FPCameraUseMouse(FP_Camera, True);

    TPCameraSetOcclusionEnabled(True);
  end;

  procedure UpdateGame(DeltaTime: single);
  var
    NewFarPlane: double;
    PlayerPos: TVector3;
    JumpPressed: boolean;
    ShootPressed: boolean;
  begin
    JumpPressed := IsKeyPressed(KEY_SPACE);
    ShootPressed := IsMouseButtonPressed(MOUSE_LEFT_BUTTON);

    if Assigned(PlayerActor) then
    begin
      PlayerActor.SetInputState(
        IsKeyDown(KEY_W),
        IsKeyDown(KEY_S),
        IsKeyDown(KEY_A),
        IsKeyDown(KEY_D),
        JumpPressed,
        ShootPressed
        );

      // Проверяем прыжок
      if PlayerActor.IsJumpJustPressed and PlayerActor.OnGround then
      begin
        PlayerActor.SetAnimState(asJump);
      end
      else if IsKeyDown(KEY_W) or IsKeyDown(KEY_S) or IsKeyDown(KEY_A) or
        IsKeyDown(KEY_D) then
      begin
        if PlayerActor.OnGround and not PlayerActor.IsJumping then
        begin
          if IsKeyDown(KEY_LEFT_SHIFT) or IsKeyDown(KEY_RIGHT_SHIFT) then
          begin
            PlayerActor.SetAnimState(asRun);
            PlayerActor.WalkSpeed := PLAYER_RUN_SPEED;
          end
          else
          begin
            PlayerActor.SetAnimState(asWalk);
            PlayerActor.WalkSpeed := PLAYER_SPEED;
          end;
        end;
      end
      else
      begin
        if PlayerActor.OnGround then
          PlayerActor.SetAnimState(asIdle);
      end;
    end;

    if IsKeyPressed(KEY_F1) then
      ShowDebug := not ShowDebug;

    // Переключение между камерами
    if IsKeyPressed(KEY_C) then
    begin
      if CurrentCameraMode = 0 then
      begin
        CurrentCameraMode := 1;
        PlayerPos := PlayerActor.GetPosition;
        FPCameraSetPosition(FP_Camera, PlayerPos);
        FP_Camera.ViewAngles := TP_Camera.ViewAngles;
        FPCameraUpdate(FP_Camera);
        TPCameraSetOcclusionEnabled(False);

        if MouseLook then
          FPCameraUseMouse(FP_Camera, True)
        else
          FPCameraUseMouse(FP_Camera, False);
      end
      else
      begin
        CurrentCameraMode := 0;
        PlayerPos := PlayerActor.GetPosition + Vector3Create(0, CAMERA_OFFSET_HEIGHT, 0);
        TPCameraSetPosition(TP_Camera, PlayerPos);
        TP_Camera.ViewAngles := FP_Camera.ViewAngles;
        TPCameraUpdate(TP_Camera);
        TPCameraSetOcclusionEnabled(True);

        if MouseLook then
          TPCameraUseMouse(TP_Camera, True, -1)
        else
          TPCameraUseMouse(TP_Camera, False, -1);
      end;
    end;

    // Toggle Mouse
    if IsKeyPressed(KEY_M) then
    begin
      MouseLook := not MouseLook;
      if MouseLook then
      begin
        if CurrentCameraMode = 0 then
          TPCameraUseMouse(TP_Camera, True, -1)
        else
          FPCameraUseMouse(FP_Camera, True);
        if IsWindowFocused then DisableCursor;
      end
      else
      begin
        if CurrentCameraMode = 0 then
          TPCameraUseMouse(TP_Camera, False, -1)
        else
          FPCameraUseMouse(FP_Camera, False);
        EnableCursor;
      end;
    end;

    // Управление дальностью отсечения
    if IsKeyDown(KEY_UP) then
    begin
      NewFarPlane := TPCameraGetFarPlane(TP_Camera) + 10.0 * DeltaTime;
      if NewFarPlane > 200.0 then NewFarPlane := 200.0;
      TPCameraSetFarPlane(TP_Camera, NewFarPlane);
      FPCameraSetFarPlane(FP_Camera, NewFarPlane);
    end;

    if IsKeyDown(KEY_DOWN) then
    begin
      NewFarPlane := TPCameraGetFarPlane(TP_Camera) - 10.0 * DeltaTime;
      if NewFarPlane < 5.0 then NewFarPlane := 5.0;
      TPCameraSetFarPlane(TP_Camera, NewFarPlane);
      FPCameraSetFarPlane(FP_Camera, NewFarPlane);
    end;

    if IsKeyPressed(KEY_ONE) then
    begin
      TPCameraToggleLayer(TP_Camera, R3D_LAYER_01);
      FPCameraToggleLayer(FP_Camera, R3D_LAYER_01);
    end;

    if IsKeyPressed(KEY_TWO) then
    begin
      TPCameraToggleLayer(TP_Camera, R3D_LAYER_02);
      FPCameraToggleLayer(FP_Camera, R3D_LAYER_02);
    end;

    if IsKeyPressed(KEY_ZERO) then
    begin
      TPCameraSetCullMask(TP_Camera, R3D_LAYER_ALL);
      FPCameraSetCullMask(FP_Camera, R3D_LAYER_ALL);
    end;

    if IsKeyPressed(KEY_X) then
    begin
      XRayMode := not XRayMode;
      if XRayMode then
        TPCameraSetOcclusionEnabled(False)
      else
        TPCameraSetOcclusionEnabled(True);
    end;

    Engine.Update(DeltaTime);

    if CameraInitialized then
    begin
      if CurrentCameraMode = 0 then
      begin
        PlayerPos := PlayerActor.GetPosition + Vector3Create(0, CAMERA_OFFSET_HEIGHT, 0);
        TPCameraSetTarget(TP_Camera, PlayerPos);
        TPCameraUpdate(TP_Camera);
      end
      else
      begin
        PlayerPos := PlayerActor.GetPosition;
        FPCameraSetPosition(FP_Camera, PlayerPos);
        FPCameraUpdate(FP_Camera);
      end;
    end;
  end;

  procedure RenderGame;
  var
    Pos: TVector3;
    Quat: TQuaternion;
    TargetPos: TVector3;
    IsOccluded: boolean;
    CameraModeText: string;
    CurrentViewCamera: TR3D_Camera;
    RayStart, RayEnd: TVector3;
    ProjectileCount: integer;
    ZombieHealth: string;
    ZombieStateText: string;

    Dir, StartPos, EndPos: TVector3;
  begin
    BeginDrawing();
    ClearBackground(SKYBLUE);

    if CameraInitialized then
    begin
      if CurrentCameraMode = 0 then
        TPCameraBeginMode3D(TP_Camera)
      else
        FPCameraBeginMode3D(FP_Camera);
    end;

    if CurrentCameraMode = 0 then
      CurrentViewCamera := TP_Camera.ViewCamera
    else
      CurrentViewCamera := FP_Camera.ViewCamera;

    R3D_Begin(R3D_CameraToRL(CurrentViewCamera));
    Engine.Render();
    R3D_End;

    // ===== ДЕБАГ ОТРИСОВКА =====
    if ShowDebug then
    begin
      // Фрустум камеры
      if CurrentCameraMode = 0 then
        DrawCameraFrustumFP(TP_Camera, YELLOW);

      // Отладка игрока
      if Assigned(PlayerActor) then
      begin
        BeginMode3D(R3D_CameraToRL(CurrentViewCamera));

        Pos := PlayerActor.GetPosition;
        Quat := PlayerActor.GetQuaternion;

        // Позиция игрока
        DrawSphere(Pos, 0.05, YELLOW);

        // Визуализация луча для проверки земли
        RayStart := Pos;
        RayEnd := Vector3Add(Pos, Vector3Create(0, -GROUND_RAY_LENGTH, 0));

        if PlayerActor.RayHit then
        begin
          DrawLine3D(RayStart, PlayerActor.RayHitPoint, GREEN);
          DrawSphere(PlayerActor.RayHitPoint, 0.05, GREEN);
          // Нормаль
          DrawLine3D(PlayerActor.RayHitPoint,
            Vector3Add(PlayerActor.RayHitPoint,
            Vector3Scale(PlayerActor.RayHitNormal, 0.1)),
            BLUE);
        end
        else
        begin
          DrawLine3D(RayStart, RayEnd, RED);
          DrawSphere(RayEnd, 0.05, RED);
        end;

        Pos := PlayerActor.GetPosition;
        Quat := PlayerActor.GetQuaternion;

        Dir := Vector3Transform(Vector3Create(0, 1, 0), QuaternionToMatrix(Quat));

        StartPos := Vector3Add(Pos, Vector3Scale(Dir, -PlayerActor.CapsuleHeight / 2));
        EndPos := Vector3Add(Pos, Vector3Scale(Dir, PlayerActor.CapsuleHeight / 2));

        DrawCapsuleWires(StartPos, EndPos, PlayerActor.CapsuleRadius, 8, 8, GREEN);



        Pos := Zombie.GetPosition;
        Quat := Zombie.GetQuaternion;

        Dir := Vector3Transform(Vector3Create(0, 1, 0),
          QuaternionToMatrix(Quat));

        StartPos := Vector3Add(Pos, Vector3Scale(Dir,
          -Zombie.CapsuleHeight / 2));
        EndPos := Vector3Add(Pos, Vector3Scale(Dir, Zombie.CapsuleHeight / 2));

        DrawCapsuleWires(StartPos, EndPos, Zombie.CapsuleRadius, 8,
          8, GREENYELLOW);


        // Occlusion отладка
        if CurrentCameraMode = 0 then
        begin
          TargetPos := PlayerActor.GetPosition + Vector3Create(0, 0.5, 0);
          IsOccluded := TPCameraCheckOcclusionWithPhysics(TP_Camera,
            TargetPos, Engine.Physics, PlayerActor, [0]);
          DrawOcclusionDebug(TP_Camera, TargetPos, IsOccluded);
        end;

        EndMode3D;
      end;
    end;

    if CameraInitialized then
    begin
      if CurrentCameraMode = 0 then
        TPCameraEndMode3D
      else
        FPCameraEndMode3D;
    end;

    // ===== HUD =====
    DrawFPS(10, 10);

    if Assigned(PlayerActor) then
    begin
      if CurrentCameraMode = 0 then
        CameraModeText := 'Third Person'
      else
        CameraModeText := 'First Person';

      DrawText(PChar('Camera: ' + CameraModeText), 10, 40, 20,
        IfThenColor(CurrentCameraMode = 0, GREEN, YELLOW));

      DrawText(PChar('On Ground: ' + BoolToStr(PlayerActor.OnGround, 'Yes', 'No')),
        10, 70, 20,
        IfThenColor(PlayerActor.OnGround, GREEN, RED));
      DrawText(PChar('Is Jumping: ' + BoolToStr(PlayerActor.IsJumping, 'Yes', 'No')),
        10, 100, 20, WHITE);
      DrawText(PChar('Ray Hit: ' + BoolToStr(PlayerActor.RayHit, 'Yes', 'No')),
        10, 130, 20, WHITE);
      DrawText(PChar('Y: ' + FormatFloat('0.00', PlayerActor.GetPosition.y)),
        10, 160, 20, WHITE);
      DrawText(PChar('Far Plane: ' + FormatFloat('0.00',
        TPCameraGetFarPlane(TP_Camera))),
        10, 190, 20, WHITE);
      DrawText(PChar('Mouse: ' + IfThenStr(MouseLook, 'ON', 'OFF')), 10, 220, 20,
        IfThenColor(MouseLook, GREEN, RED));
      DrawText(PChar('Anim: ' + PlayerActor.CurrentAnimation), 10, 250, 20, WHITE);



      // Информация о зомби
      if Assigned(Zombie) then
      begin
        ZombieHealth := FormatFloat('0.0', Zombie.Health);
        DrawText(PChar('Zombie Health: ' + ZombieHealth), 10, 310, 20,
          IfThenColor(Zombie.Health > 50, GREEN, RED));

        case Zombie.ZombieState of
          zsIdle: ZombieStateText := 'Idle';
          zsChase: ZombieStateText := 'Chase';
          zsAttack: ZombieStateText := 'Attack';
          zsDead: ZombieStateText := 'Dead';
          zsHitReact: ZombieStateText := 'HitReact';
          else
            ZombieStateText := 'Unknown';
        end;
        DrawText(PChar('Zombie State: ' + ZombieStateText), 10, 340, 20, WHITE);
      end;

      DrawText('WASD - Move | SPACE - Jump | LMB - Shoot', 10, 370, 20, WHITE);
      DrawText('C - Switch Camera | M - Toggle Mouse | F1 - Debug', 10, 400, 20, WHITE);
    end;
    EndDrawing();
  end;

  procedure CleanupGame;
  begin
    if Assigned(Engine) then
      Engine.Free;
    R3D_Close;
    CloseWindow;
  end;

begin
  InitGame;

  while not WindowShouldClose do
  begin
    UpdateGame(GetFrameTime);
    RenderGame;
  end;

  CleanupGame;
end.
