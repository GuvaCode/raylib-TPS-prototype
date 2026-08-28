unit rlTPCamera;

{$mode ObjFPC}{$H+}

interface

uses
  Kraft, Raylib, RayMath, Math, rlgl, r3d, ModelEngine;

type
  TTPCameraControls = (
    MOVE_FRONT = 0,
    MOVE_BACK,
    MOVE_RIGHT,
    MOVE_LEFT,
    MOVE_UP,
    MOVE_DOWN,
    TURN_LEFT,
    TURN_RIGHT,
    TURN_UP,
    TURN_DOWN,
    SPRINT,
    LAST_CONTROL
  );

  { TTPCamera - использует TR3D_Camera }
  TTPCamera = record
    ControlsKeys: array[TTPCameraControls] of integer;
    MoveSpeed: TVector3;
    TurnSpeed: TVector2;
    UseMouse: boolean;
    UseMouseButton: integer;
    MouseSensitivity: single;
    MinimumViewY: single;
    MaximumViewY: single;
    CameraPosition: TVector3;
    CameraPullbackDistance: single;
    ViewCamera: TR3D_Camera;
    ViewForward: TVector3;
    FOV: TVector2;
    ViewAngles: TVector2;
    Focused: boolean;
    NearPlane: double;
    FarPlane: double;
    SmoothFollow: boolean;
    SmoothSpeed: single;
    TargetPosition: TVector3;
  end;
  PPTpCamera = ^TTPCamera;

// Процедуры и функции
procedure TPCameraInit(var Camera: TTPCamera; FOVY: single; Position: TVector3);
procedure TPCameraUseMouse(var Camera: TTPCamera; UseMouse: boolean; Button: integer);
function TPCameraGetPosition(var Camera: TTPCamera): TVector3;
procedure TPCameraSetPosition(var Camera: TTPCamera; Position: TVector3);
procedure TPCameraSetTarget(var Camera: TTPCamera; Target: TVector3);
function TPCameraGetViewRay(var Camera: TTPCamera): TRay;
procedure TPCameraUpdate(var Camera: TTPCamera);
procedure TPCameraBeginMode3D(var Camera: TTPCamera);
procedure TPCameraEndMode3D;

// Функции для управления слоями и отсечением (Frustum Culling)
procedure TPCameraSetCullMask(var Camera: TTPCamera; Mask: TR3D_Layer);
procedure TPCameraEnableLayer(var Camera: TTPCamera; Layer: TR3D_Layer);
procedure TPCameraDisableLayer(var Camera: TTPCamera; Layer: TR3D_Layer);
procedure TPCameraToggleLayer(var Camera: TTPCamera; Layer: TR3D_Layer);
function TPCameraGetCullMask(var Camera: TTPCamera): TR3D_Layer;
procedure TPCameraSetNearPlane(var Camera: TTPCamera; NearPlane: double);
procedure TPCameraSetFarPlane(var Camera: TTPCamera; FarPlane: double);
function TPCameraGetNearPlane(var Camera: TTPCamera): double;
function TPCameraGetFarPlane(var Camera: TTPCamera): double;

// Функции для получения направлений из углов (экспортируем для использования в основной программе)
function GetForwardFromAngles(Yaw, Pitch: single): TVector3;
function GetRightFromAngles(Yaw, Pitch: single): TVector3;
function GetUpFromAngles(Yaw, Pitch: single): TVector3;



function TPCameraCheckOcclusionWithPhysics(var Camera: TTPCamera;
  TargetPos: TVector3;
  PhysicsEngine: TKraft;
  IgnoreActor: TModelActor = nil;
  CollisionGroups: TKraftRigidBodyCollisionGroups = [0..31]): boolean;

 procedure TPCameraSetOcclusionEnabled(Enabled: boolean);
 function TPCameraGetOcclusionEnabled: boolean;

 procedure DrawOcclusionDebug(var Camera: TTPCamera; TargetPos: TVector3; IsOccluded: boolean);

 { Функция для отрисовки Frustum камеры }
 procedure DrawCameraFrustumFP(var Camera: TTPCamera; Color: TColor);



implementation
var
  FOcclusionEnabled: boolean = True;

  function RaylibVector3ToKraftVector3(const V: TVector3): TKraftVector3;
  begin
    Result.x := V.x;
    Result.y := V.y;
    Result.z := V.z;
  end;

  function KraftVector3ToRaylibVector3(const V: TKraftVector3): TVector3;
  begin
    Result.x := V.x;
    Result.y := V.y;
    Result.z := V.z;
  end;

  function TKraftVector3ToVector3(const V: TKraftVector3): TVector3;
  begin
    Result.x := V.x;
    Result.y := V.y;
    Result.z := V.z;
  end;

  function Vector3ToTKraftVector3(const V: TVector3): TKraftVector3;
  begin
    Result.x := V.x;
    Result.y := V.y;
    Result.z := V.z;
  end;

{ Преобразование углов Эйлера в кватернион }
function EulerToQuaternion(Yaw, Pitch: single): TQuaternion;
var
  Qyaw, Qpitch: TQuaternion;
begin
  Qyaw := QuaternionFromEuler(0, Yaw, 0);
  Qpitch := QuaternionFromEuler(Pitch, 0, 0);
  Result := QuaternionMultiply(Qyaw, Qpitch);
end;

{ Получение forward направления из углов }
function GetForwardFromAngles(Yaw, Pitch: single): TVector3;
var
  Quat: TQuaternion;
begin
  Quat := EulerToQuaternion(Yaw, Pitch);
  Result := Vector3Transform(Vector3Create(0, 0, -1), QuaternionToMatrix(Quat));
end;

{ Получение right направления из углов }
function GetRightFromAngles(Yaw, Pitch: single): TVector3;
var
  Quat: TQuaternion;
begin
  Quat := EulerToQuaternion(Yaw, Pitch);
  Result := Vector3Transform(Vector3Create(1, 0, 0), QuaternionToMatrix(Quat));
end;

{ Получение up направления из углов }
function GetUpFromAngles(Yaw, Pitch: single): TVector3;
var
  Quat: TQuaternion;
begin
  Quat := EulerToQuaternion(Yaw, Pitch);
  Result := Vector3Transform(Vector3Create(0, 1, 0), QuaternionToMatrix(Quat));
end;

function TPCameraCheckOcclusionWithPhysics(var Camera: TTPCamera;
  TargetPos: TVector3;
  PhysicsEngine: TKraft;
  IgnoreActor: TModelActor = nil;
  CollisionGroups: TKraftRigidBodyCollisionGroups = [0..31]): boolean;
var
  StartPos, EndPos: TVector3;
  Dir: TVector3;
  Distance: single;
  RayOrigin, RayDirection: TKraftVector3;
  MaxTime: TKraftScalar;
  HitShape: TKraftShape;
  HitTime: TKraftScalar;
  HitPoint, HitNormal: TKraftVector3;
  HitRigidBody: TKraftRigidBody;
  ShapeActor: TModelActor;
  IgnoreActorPtr: pointer;
begin
  Result := False;

  if not FOcclusionEnabled then
    Exit;

  StartPos := Camera.ViewCamera.position;
  EndPos := TargetPos;

  Dir := Vector3Subtract(EndPos, StartPos);
  Distance := Vector3Length(Dir);

  // Если расстояние слишком маленькое - считаем что есть перекрытие
  if Distance < 0.1 then
  begin
    Result := True;
    Exit;
  end;

  // Преобразуем в формат Kraft
  RayOrigin := Vector3ToTKraftVector3(StartPos);
  RayDirection := Vector3ToTKraftVector3(Vector3Normalize(Dir));
  MaxTime := Distance + 0.1; // небольшой запас

  // Получаем указатель на игнорируемый актор
  if Assigned(IgnoreActor) then
    IgnoreActorPtr := IgnoreActor
  else
    IgnoreActorPtr := nil;

  // Выполняем физический Raycast через Kraft
  if PhysicsEngine.RayCast(
    RayOrigin,                    // Начало луча
    RayDirection,                 // Направление
    MaxTime,                      // Максимальная дистанция
    HitShape,                     // Найденная форма
    HitTime,                      // Время столкновения
    HitPoint,                     // Точка столкновения
    HitNormal,                    // Нормаль
    CollisionGroups               // Группы коллизий
  ) then
  begin
    // Проверяем, не попали ли в игнорируемый объект
    if Assigned(HitShape) and Assigned(HitShape.RigidBody) then
    begin
      // Проверяем UserData - там может быть указатель на TModelActor
      if (IgnoreActorPtr <> nil) and (HitShape.RigidBody.UserData = IgnoreActorPtr) then
      begin
        // Попали в игнорируемый объект - считаем что перекрытия нет
        Result := False;
        Exit;
      end;

      // Проверяем, попали ли в Map (статический объект) или другой объект
      // который должен блокировать видимость
      if HitTime < MaxTime - 0.01 then
        Result := True;
    end;
  end;
end;

procedure TPCameraSetOcclusionEnabled(Enabled: boolean);
begin
   FOcclusionEnabled := Enabled;
end;

function TPCameraGetOcclusionEnabled: boolean;
begin
   Result := FOcclusionEnabled;
end;

procedure DrawOcclusionDebug(var Camera: TTPCamera; TargetPos: TVector3; IsOccluded: boolean);
begin


  if IsOccluded then
    DrawLine3D(Camera.ViewCamera.position, TargetPos, RED)
  else
    DrawLine3D(Camera.ViewCamera.position, TargetPos, GREEN);
end;

{ Функция для отрисовки Frustum камеры }
procedure DrawCameraFrustumFP(var Camera: TTPCamera; Color: TColor);
var
  Aspect: single;
  ForwardVec, RightVec, UpVec: TVector3;
  CamPos: TVector3;
  NearHeight, NearWidth: single;
  FarHeight, FarWidth: single;
  NearCenter, FarCenter: TVector3;
  FrustumPoints: array[0..7] of TVector3;
  i: integer;
begin
  Aspect := GetScreenWidth / GetScreenHeight;

  ForwardVec := GetForwardFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);
  RightVec := GetRightFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);
  UpVec := GetUpFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);

  CamPos := Camera.CameraPosition;

  NearHeight := 2.0 * Camera.NearPlane * tan(Camera.FOV.y * 0.5 * DEG2RAD);
  NearWidth := NearHeight * Aspect;

  FarHeight := 2.0 * Camera.FarPlane * tan(Camera.FOV.y * 0.5 * DEG2RAD);
  FarWidth := FarHeight * Aspect;

  NearCenter := Vector3Add(CamPos, Vector3Scale(ForwardVec, Camera.NearPlane));
  FarCenter := Vector3Add(CamPos, Vector3Scale(ForwardVec, Camera.FarPlane));

  FrustumPoints[0] := Vector3Add(Vector3Add(NearCenter, Vector3Scale(RightVec, -NearWidth/2)), Vector3Scale(UpVec, -NearHeight/2));
  FrustumPoints[1] := Vector3Add(Vector3Add(NearCenter, Vector3Scale(RightVec, NearWidth/2)), Vector3Scale(UpVec, -NearHeight/2));
  FrustumPoints[2] := Vector3Add(Vector3Add(NearCenter, Vector3Scale(RightVec, NearWidth/2)), Vector3Scale(UpVec, NearHeight/2));
  FrustumPoints[3] := Vector3Add(Vector3Add(NearCenter, Vector3Scale(RightVec, -NearWidth/2)), Vector3Scale(UpVec, NearHeight/2));
  FrustumPoints[4] := Vector3Add(Vector3Add(FarCenter, Vector3Scale(RightVec, -FarWidth/2)), Vector3Scale(UpVec, -FarHeight/2));
  FrustumPoints[5] := Vector3Add(Vector3Add(FarCenter, Vector3Scale(RightVec, FarWidth/2)), Vector3Scale(UpVec, -FarHeight/2));
  FrustumPoints[6] := Vector3Add(Vector3Add(FarCenter, Vector3Scale(RightVec, FarWidth/2)), Vector3Scale(UpVec, FarHeight/2));
  FrustumPoints[7] := Vector3Add(Vector3Add(FarCenter, Vector3Scale(RightVec, -FarWidth/2)), Vector3Scale(UpVec, FarHeight/2));

  DrawLine3D(FrustumPoints[0], FrustumPoints[1], Color);
  DrawLine3D(FrustumPoints[1], FrustumPoints[2], Color);
  DrawLine3D(FrustumPoints[2], FrustumPoints[3], Color);
  DrawLine3D(FrustumPoints[3], FrustumPoints[0], Color);
  DrawLine3D(FrustumPoints[4], FrustumPoints[5], Color);
  DrawLine3D(FrustumPoints[5], FrustumPoints[6], Color);
  DrawLine3D(FrustumPoints[6], FrustumPoints[7], Color);
  DrawLine3D(FrustumPoints[7], FrustumPoints[4], Color);

  for i := 0 to 3 do
    DrawLine3D(FrustumPoints[i], FrustumPoints[i+4], Color);
end;

{ Обновление соотношения сторон }
procedure ResizeTPOrbitCameraView(var Camera: TTPCamera);
var
  Width, Height: single;
begin
  Width := GetScreenWidth;
  Height := GetScreenHeight;

  if Height <> 0 then
    Camera.FOV.x := Camera.FOV.y * (Width / Height);
end;

{ Инициализация камеры }
procedure TPCameraInit(var Camera: TTPCamera; FOVY: single; Position: TVector3);
begin
  FillChar(Camera, SizeOf(TTPCamera), 0);

  // Настройка клавиш управления
  Camera.ControlsKeys[MOVE_FRONT] := KEY_W;
  Camera.ControlsKeys[MOVE_BACK] := KEY_S;
  Camera.ControlsKeys[MOVE_RIGHT] := KEY_D;
  Camera.ControlsKeys[MOVE_LEFT] := KEY_A;
  Camera.ControlsKeys[MOVE_UP] := KEY_E;
  Camera.ControlsKeys[MOVE_DOWN] := KEY_Q;
  Camera.ControlsKeys[TURN_LEFT] := KEY_LEFT;
  Camera.ControlsKeys[TURN_RIGHT] := KEY_RIGHT;
  Camera.ControlsKeys[TURN_UP] := KEY_UP;
  Camera.ControlsKeys[TURN_DOWN] := KEY_DOWN;
  Camera.ControlsKeys[SPRINT] := KEY_LEFT_SHIFT;

  // Настройки движения
  Camera.MoveSpeed := Vector3Create(3, 3, 3);
  Camera.TurnSpeed := Vector2Create(90, 90);
  Camera.MouseSensitivity := 600;
  Camera.MinimumViewY := -89.0;
  Camera.MaximumViewY := 89.0;
  Camera.Focused := IsWindowFocused;
  Camera.CameraPullbackDistance := 5;
  Camera.ViewAngles := Vector2Create(0, -15 * DEG2RAD);
  Camera.CameraPosition := Position;
  Camera.TargetPosition := Position;
  Camera.FOV.y := FOVY;
  Camera.SmoothFollow := False;
  Camera.SmoothSpeed := 6.0;

  // Инициализация TR3D_Camera
  Camera.ViewCamera.position := Vector3Add(Position, Vector3Create(0, 0, Camera.CameraPullbackDistance));
  Camera.ViewCamera.rotation := EulerToQuaternion(0, -15 * DEG2RAD);
  Camera.ViewCamera.fovy := FOVY;
  Camera.ViewCamera.nearPlane := 0.01;
  Camera.ViewCamera.farPlane := 1000.0;
  Camera.ViewCamera.cullMask := R3D_LAYER_ALL;
  Camera.ViewCamera.projection := R3D_PROJECTION_PERSPECTIVE;

  Camera.NearPlane := 0.01;
  Camera.FarPlane := 1000.0;

  ResizeTPOrbitCameraView(Camera);
  TPCameraUseMouse(Camera, True, -1);
end;

{ Настройка использования мыши }
procedure TPCameraUseMouse(var Camera: TTPCamera; UseMouse: boolean; Button: integer);
begin
  Camera.UseMouse := UseMouse;
  Camera.UseMouseButton := Button;

  // Если мышь используется без кнопки - скрываем курсор
  if UseMouse and (Button < 0) and IsWindowFocused then
    DisableCursor
  else if IsWindowFocused then
    EnableCursor;
end;

{ Получение позиции камеры }
function TPCameraGetPosition(var Camera: TTPCamera): TVector3;
begin
  Result := Camera.CameraPosition;
end;

{ Установка позиции камеры }
procedure TPCameraSetPosition(var Camera: TTPCamera; Position: TVector3);
begin
  Camera.CameraPosition := Position;
  Camera.TargetPosition := Position;
end;

{ Установка цели камеры }
procedure TPCameraSetTarget(var Camera: TTPCamera; Target: TVector3);
begin
  Camera.TargetPosition := Target;
end;

{ Получение луча из камеры }
function TPCameraGetViewRay(var Camera: TTPCamera): TRay;
begin
  Result.position := Camera.ViewCamera.position;
  Result.direction := GetForwardFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);
end;

{ Вспомогательная функция для получения скорости по оси }
function GetSpeedForAxis(var Camera: TTPCamera; Axis: TTPCameraControls; Speed: single): single;
begin
  Result := 0;
  if Camera.ControlsKeys[Axis] = -1 then Exit;

  if IsKeyDown(Camera.ControlsKeys[Axis]) then
  begin
    Result := Speed * GetFrameTime;
    if IsKeyDown(Camera.ControlsKeys[SPRINT]) then
      Result := Result * 2.0;
  end;
end;

{ Обновление камеры }
procedure TPCameraUpdate(var Camera: TTPCamera);
var
  MousePositionDelta: TVector2;
  MouseWheelMove: single;
  Direction: array[0..ord(MOVE_DOWN)] of single;
  UseMouse: boolean;
  TurnRotation, TiltRotation: single;
  MoveVec: TVector3;
  ForwardVec, RightVec, UpVec: TVector3;
  SmoothPosition: TVector3;
  YawAngle, PitchAngle: single;
  CamOffset: TVector3;
begin
  if IsWindowResized then
    ResizeTPOrbitCameraView(Camera);

  // Обновляем фокус окна
  if IsWindowFocused <> Camera.Focused then
  begin
    Camera.Focused := IsWindowFocused;
    if Camera.Focused then
    begin
      if Camera.UseMouse and (Camera.UseMouseButton < 0) then
        DisableCursor
      else
        EnableCursor;
    end
    else
    begin
      EnableCursor;
    end;
  end;

  // Получаем ввод
  MousePositionDelta := GetMouseDelta;
  MouseWheelMove := GetMouseWheelMove;

  // Клавиатурный ввод для движения
  Direction[0] := -GetSpeedForAxis(Camera, MOVE_FRONT, Camera.MoveSpeed.z);
  Direction[1] := -GetSpeedForAxis(Camera, MOVE_BACK, Camera.MoveSpeed.z);
  Direction[2] := GetSpeedForAxis(Camera, MOVE_RIGHT, Camera.MoveSpeed.x);
  Direction[3] := GetSpeedForAxis(Camera, MOVE_LEFT, Camera.MoveSpeed.x);
  Direction[4] := GetSpeedForAxis(Camera, MOVE_UP, Camera.MoveSpeed.y);
  Direction[5] := GetSpeedForAxis(Camera, MOVE_DOWN, Camera.MoveSpeed.y);

  // Проверяем использование мыши
  UseMouse := Camera.UseMouse and
              ((Camera.UseMouseButton < 0) or IsMouseButtonDown(Camera.UseMouseButton));

  // Поворот от клавиш
  TurnRotation := GetSpeedForAxis(Camera, TURN_RIGHT, Camera.TurnSpeed.x) -
                  GetSpeedForAxis(Camera, TURN_LEFT, Camera.TurnSpeed.x);
  TiltRotation := GetSpeedForAxis(Camera, TURN_UP, Camera.TurnSpeed.y) -
                  GetSpeedForAxis(Camera, TURN_DOWN, Camera.TurnSpeed.y);

  if TurnRotation <> 0 then
    Camera.ViewAngles.x := Camera.ViewAngles.x - TurnRotation * DEG2RAD;

  if TiltRotation <> 0 then
    Camera.ViewAngles.y := Camera.ViewAngles.y + TiltRotation * DEG2RAD;

  // Поворот от мыши
  if UseMouse and Camera.Focused then
  begin
    Camera.ViewAngles.x := Camera.ViewAngles.x - (MousePositionDelta.x / Camera.MouseSensitivity);
    Camera.ViewAngles.y := Camera.ViewAngles.y + (MousePositionDelta.y / -Camera.MouseSensitivity);
  end;

  // Ограничиваем углы
  if Camera.ViewAngles.y < Camera.MinimumViewY * DEG2RAD then
    Camera.ViewAngles.y := Camera.MinimumViewY * DEG2RAD
  else if Camera.ViewAngles.y > Camera.MaximumViewY * DEG2RAD then
    Camera.ViewAngles.y := Camera.MaximumViewY * DEG2RAD;

  // Получаем направления из углов
  ForwardVec := GetForwardFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);
  RightVec := GetRightFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);
  UpVec := GetUpFromAngles(Camera.ViewAngles.x, Camera.ViewAngles.y);

  // Движение
  MoveVec := Vector3Create(0, 0, 0);
  MoveVec.z := Direction[ord(MOVE_FRONT)] - Direction[ord(MOVE_BACK)];
  MoveVec.x := Direction[ord(MOVE_RIGHT)] - Direction[ord(MOVE_LEFT)];

  // Zoom колесиком мыши
  Camera.CameraPullbackDistance := Camera.CameraPullbackDistance - MouseWheelMove;
  if Camera.CameraPullbackDistance < 1 then
    Camera.CameraPullbackDistance := 1;
  if Camera.CameraPullbackDistance > 20 then
    Camera.CameraPullbackDistance := 20;

  // Перемещение в локальном пространстве
  if MoveVec.z <> 0 then
    Camera.CameraPosition := Vector3Add(Camera.CameraPosition, Vector3Scale(ForwardVec, MoveVec.z));
  if MoveVec.x <> 0 then
    Camera.CameraPosition := Vector3Add(Camera.CameraPosition, Vector3Scale(RightVec, MoveVec.x));
  if MoveVec.y <> 0 then
    Camera.CameraPosition := Vector3Add(Camera.CameraPosition, Vector3Scale(UpVec, MoveVec.y));

  // Плавное следование
  if Camera.SmoothFollow then
  begin
    SmoothPosition := Vector3Lerp(Camera.CameraPosition, Camera.TargetPosition,
                                   1.0 - exp(-Camera.SmoothSpeed * GetFrameTime));
    Camera.CameraPosition := SmoothPosition;
  end;

  // Обновляем позицию камеры в пространстве (отодвигаем назад)
  Camera.ViewCamera.position := Vector3Add(Camera.CameraPosition,
                                           Vector3Scale(ForwardVec, -Camera.CameraPullbackDistance));

  // Обновляем поворот камеры через кватернион
  YawAngle := Camera.ViewAngles.x;
  PitchAngle := Camera.ViewAngles.y;
  Camera.ViewCamera.rotation := EulerToQuaternion(YawAngle, PitchAngle);
end;

{ Начало 3D режима с камерой }
procedure TPCameraBeginMode3D(var Camera: TTPCamera);
var
  Aspect: single;
  MatView, MatProj: TMatrix;
begin
  Aspect := GetScreenWidth / GetScreenHeight;

  rlDrawRenderBatchActive;

  // Устанавливаем проекционную матрицу
  rlMatrixMode(RL_PROJECTION);
  rlPushMatrix;
  rlLoadIdentity;

  MatProj := R3D_GetCameraProj(Camera.ViewCamera, Aspect);
  rlMultMatrixf(MatrixToFloatV(MatProj).v);

  // Устанавливаем видовую матрицу
  rlMatrixMode(RL_MODELVIEW);
  rlLoadIdentity;

  MatView := R3D_GetCameraView(Camera.ViewCamera);
  rlMultMatrixf(MatrixToFloatV(MatView).v);

  rlEnableDepthTest;
end;

{ Конец 3D режима }
procedure TPCameraEndMode3D;
begin
  rlMatrixMode(RL_PROJECTION);
  rlPopMatrix;
  rlMatrixMode(RL_MODELVIEW);
  rlLoadIdentity;
end;

{ ======================================== }
{ Функции для управления слоями и отсечением }
{ ======================================== }

procedure TPCameraSetCullMask(var Camera: TTPCamera; Mask: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Mask;
end;

procedure TPCameraEnableLayer(var Camera: TTPCamera; Layer: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Camera.ViewCamera.cullMask or Layer;
end;

procedure TPCameraDisableLayer(var Camera: TTPCamera; Layer: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Camera.ViewCamera.cullMask and not Layer;
end;

procedure TPCameraToggleLayer(var Camera: TTPCamera; Layer: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Camera.ViewCamera.cullMask xor Layer;
end;

function TPCameraGetCullMask(var Camera: TTPCamera): TR3D_Layer;
begin
  Result := Camera.ViewCamera.cullMask;
end;

procedure TPCameraSetNearPlane(var Camera: TTPCamera; NearPlane: double);
begin
  Camera.ViewCamera.nearPlane := NearPlane;
  Camera.NearPlane := NearPlane;
end;

procedure TPCameraSetFarPlane(var Camera: TTPCamera; FarPlane: double);
begin
  Camera.ViewCamera.farPlane := FarPlane;
  Camera.FarPlane := FarPlane;
end;

function TPCameraGetNearPlane(var Camera: TTPCamera): double;
begin
  Result := Camera.ViewCamera.nearPlane;
end;

function TPCameraGetFarPlane(var Camera: TTPCamera): double;
begin
  Result := Camera.ViewCamera.farPlane;
end;

end.
