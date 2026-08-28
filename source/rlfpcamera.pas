unit rlFPCamera;

{$mode ObjFPC}{$H+}

interface

uses
  Kraft, Raylib, RayMath, Math, rlgl, r3d, ModelEngine;

type
  TFPControls = (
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

  { TFPFirstPersonCamera - камера от первого лица }
  TFPFirstPersonCamera = record
    ControlsKeys: array[TFPControls] of integer;
    MoveSpeed: TVector3;
    TurnSpeed: TVector2;
    UseMouse: boolean;
    InvertY: boolean;
    MouseSensitivity: single;
    MinimumViewY: single;
    MaximumViewY: single;
    EyeHeight: single;           // Высота глаз от пола
    ForwardOffset: single;       // Смещение камеры вперед от центра игрока
    CameraPosition: TVector3;    // Позиция на уровне пола (центр игрока)
    ViewAngles: TVector2;        // yaw, pitch
    Focused: boolean;
    ViewCamera: TR3D_Camera;
    ForwardVec: TVector3;
    RightVec: TVector3;
    NearPlane: double;
    FarPlane: double;
    AllowFlight: boolean;
  end;
  PPFirstPersonCamera = ^TFPFirstPersonCamera;

// Процедуры и функции
procedure FPCameraInit(var Camera: TFPFirstPersonCamera; FOVY: single; Position: TVector3; EyeHeight: single = 1.5; ForwardOffset: single = 0.0);
procedure FPCameraUseMouse(var Camera: TFPFirstPersonCamera; UseMouse: boolean);
function FPCameraGetPosition(var Camera: TFPFirstPersonCamera): TVector3;
procedure FPCameraSetPosition(var Camera: TFPFirstPersonCamera; Position: TVector3);
function FPCameraGetViewRay(var Camera: TFPFirstPersonCamera): TRay;
procedure FPCameraUpdate(var Camera: TFPFirstPersonCamera);
procedure FPCameraBeginMode3D(var Camera: TFPFirstPersonCamera);
procedure FPCameraEndMode3D;

// Функции для управления слоями и отсечением
procedure FPCameraSetCullMask(var Camera: TFPFirstPersonCamera; Mask: TR3D_Layer);
procedure FPCameraEnableLayer(var Camera: TFPFirstPersonCamera; Layer: TR3D_Layer);
procedure FPCameraDisableLayer(var Camera: TFPFirstPersonCamera; Layer: TR3D_Layer);
procedure FPCameraToggleLayer(var Camera: TFPFirstPersonCamera; Layer: TR3D_Layer);
function FPCameraGetCullMask(var Camera: TFPFirstPersonCamera): TR3D_Layer;
procedure FPCameraSetNearPlane(var Camera: TFPFirstPersonCamera; NearPlane: double);
procedure FPCameraSetFarPlane(var Camera: TFPFirstPersonCamera; FarPlane: double);
function FPCameraGetNearPlane(var Camera: TFPFirstPersonCamera): double;
function FPCameraGetFarPlane(var Camera: TFPFirstPersonCamera): double;

// Экспортируем функции получения направлений
function GetForwardFromAnglesFP(Yaw, Pitch: single): TVector3;
function GetRightFromAnglesFP(Yaw, Pitch: single): TVector3;

implementation

{ Преобразование углов Эйлера в кватернион }
function EulerToQuaternionFP(Yaw, Pitch: single): TQuaternion;
var
  Qyaw, Qpitch: TQuaternion;
begin
  Qyaw := QuaternionFromEuler(0, Yaw, 0);
  Qpitch := QuaternionFromEuler(Pitch, 0, 0);
  Result := QuaternionMultiply(Qyaw, Qpitch);
end;

{ Получение forward направления из углов }
function GetForwardFromAnglesFP(Yaw, Pitch: single): TVector3;
var
  Quat: TQuaternion;
begin
  Quat := EulerToQuaternionFP(Yaw, Pitch);
  Result := Vector3Transform(Vector3Create(0, 0, -1), QuaternionToMatrix(Quat));
end;

{ Получение right направления из углов }
function GetRightFromAnglesFP(Yaw, Pitch: single): TVector3;
var
  Quat: TQuaternion;
begin
  Quat := EulerToQuaternionFP(Yaw, Pitch);
  Result := Vector3Transform(Vector3Create(1, 0, 0), QuaternionToMatrix(Quat));
end;

{ Получение up направления из углов }
function GetUpFromAnglesFP(Yaw, Pitch: single): TVector3;
var
  Quat: TQuaternion;
begin
  Quat := EulerToQuaternionFP(Yaw, Pitch);
  Result := Vector3Transform(Vector3Create(0, 1, 0), QuaternionToMatrix(Quat));
end;

{ Обновление соотношения сторон }
procedure ResizeFPCameraView(var Camera: TFPFirstPersonCamera);
var
  Width, Height: single;
begin
  Width := GetScreenWidth;
  Height := GetScreenHeight;

  if Height <> 0 then
    Camera.ViewCamera.fovy := Camera.ViewCamera.fovy;
end;

{ Инициализация камеры }
procedure FPCameraInit(var Camera: TFPFirstPersonCamera; FOVY: single; Position: TVector3; EyeHeight: single = 1.5; ForwardOffset: single = 0.0);
begin
  FillChar(Camera, SizeOf(TFPFirstPersonCamera), 0);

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
  Camera.MoveSpeed := Vector3Create(5, 5, 10);
  Camera.TurnSpeed := Vector2Create(90, 90);
  Camera.MouseSensitivity := 600;
  Camera.InvertY := False;
  Camera.MinimumViewY := -89.0;
  Camera.MaximumViewY := 89.0;
  Camera.Focused := IsWindowFocused;
  Camera.EyeHeight := EyeHeight;
  Camera.ForwardOffset := ForwardOffset;  // Смещение вперед
  Camera.ViewAngles := Vector2Create(0, 0);
  Camera.CameraPosition := Position;
  Camera.AllowFlight := False;

  // Инициализация TR3D_Camera
  Camera.ViewCamera.position := Vector3Add(Position, Vector3Create(0, EyeHeight, 0));
  Camera.ViewCamera.rotation := QuaternionIdentity;
  Camera.ViewCamera.fovy := FOVY;
  Camera.ViewCamera.nearPlane := 0.01;
  Camera.ViewCamera.farPlane := 1000.0;
  Camera.ViewCamera.cullMask := R3D_LAYER_ALL;
  Camera.ViewCamera.projection := R3D_PROJECTION_PERSPECTIVE;

  Camera.NearPlane := 0.01;
  Camera.FarPlane := 1000.0;

  // Вычисляем начальные направления
  Camera.ForwardVec := GetForwardFromAnglesFP(Camera.ViewAngles.x, Camera.ViewAngles.y);
  Camera.RightVec := GetRightFromAnglesFP(Camera.ViewAngles.x, Camera.ViewAngles.y);

  FPCameraUseMouse(Camera, True);
end;

{ Настройка использования мыши }
procedure FPCameraUseMouse(var Camera: TFPFirstPersonCamera; UseMouse: boolean);
begin
  Camera.UseMouse := UseMouse;

  if UseMouse and IsWindowFocused then
    DisableCursor
  else if IsWindowFocused then
    EnableCursor;
end;

{ Получение позиции камеры (на полу) }
function FPCameraGetPosition(var Camera: TFPFirstPersonCamera): TVector3;
begin
  Result := Camera.CameraPosition;
end;

{ Установка позиции камеры (на полу) }
procedure FPCameraSetPosition(var Camera: TFPFirstPersonCamera; Position: TVector3);
begin
  Camera.CameraPosition := Position;
  // Обновляем позицию камеры с учетом высоты глаз и смещения вперед
  Camera.ViewCamera.position := Vector3Add(
    Vector3Add(Position, Vector3Create(0, Camera.EyeHeight, 0)),
    Vector3Scale(Camera.ForwardVec, Camera.ForwardOffset)
  );
end;

{ Получение луча из камеры }
function FPCameraGetViewRay(var Camera: TFPFirstPersonCamera): TRay;
begin
  Result.position := Camera.ViewCamera.position;
  Result.direction := Camera.ForwardVec;
end;

{ Вспомогательная функция для получения скорости по оси }
function GetSpeedForAxisFP(var Camera: TFPFirstPersonCamera; Axis: TFPControls; Speed: single): single;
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
procedure FPCameraUpdate(var Camera: TFPFirstPersonCamera);
var
  MousePositionDelta: TVector2;
  Direction: array[0..ord(MOVE_DOWN)] of single;
  TurnRotation, TiltRotation: single;
  MoveVec: TVector3;
  yFactor: single;
begin
  // Обновляем фокус окна
  if IsWindowFocused <> Camera.Focused then
  begin
    Camera.Focused := IsWindowFocused;
    if Camera.Focused then
    begin
      if Camera.UseMouse then
        DisableCursor
      else
        EnableCursor;
    end
    else
      EnableCursor;
  end;

  // Получаем ввод
  MousePositionDelta := GetMouseDelta;

  // Клавиатурный ввод для движения
  Direction[0] := -GetSpeedForAxisFP(Camera, MOVE_FRONT, Camera.MoveSpeed.z);
  Direction[1] := -GetSpeedForAxisFP(Camera, MOVE_BACK, Camera.MoveSpeed.z);
  Direction[2] := GetSpeedForAxisFP(Camera, MOVE_RIGHT, Camera.MoveSpeed.x);
  Direction[3] := GetSpeedForAxisFP(Camera, MOVE_LEFT, Camera.MoveSpeed.x);
  Direction[4] := GetSpeedForAxisFP(Camera, MOVE_UP, Camera.MoveSpeed.y);
  Direction[5] := GetSpeedForAxisFP(Camera, MOVE_DOWN, Camera.MoveSpeed.y);

  // Поворот от клавиш
  TurnRotation := GetSpeedForAxisFP(Camera, TURN_LEFT, Camera.TurnSpeed.x) -
                  GetSpeedForAxisFP(Camera, TURN_RIGHT, Camera.TurnSpeed.x);
  TiltRotation := GetSpeedForAxisFP(Camera, TURN_DOWN, Camera.TurnSpeed.y) -
                  GetSpeedForAxisFP(Camera, TURN_UP, Camera.TurnSpeed.y);

  // Поворот по горизонтали (Yaw)
  if TurnRotation <> 0 then
    Camera.ViewAngles.x := Camera.ViewAngles.x - TurnRotation * DEG2RAD
  else if Camera.UseMouse and Camera.Focused then
    Camera.ViewAngles.x := Camera.ViewAngles.x - (MousePositionDelta.x / Camera.MouseSensitivity);

  // Поворот по вертикали (Pitch)
  yFactor := 1.0;
  if Camera.InvertY then yFactor := -1.0;

  if TiltRotation <> 0 then
    Camera.ViewAngles.y := Camera.ViewAngles.y + yFactor * TiltRotation * DEG2RAD
  else if Camera.UseMouse and Camera.Focused then
    Camera.ViewAngles.y := Camera.ViewAngles.y + (yFactor * MousePositionDelta.y / Camera.MouseSensitivity);

  // Ограничиваем углы
  if Camera.ViewAngles.y < Camera.MinimumViewY * DEG2RAD then
    Camera.ViewAngles.y := Camera.MinimumViewY * DEG2RAD
  else if Camera.ViewAngles.y > Camera.MaximumViewY * DEG2RAD then
    Camera.ViewAngles.y := Camera.MaximumViewY * DEG2RAD;

  // Обновляем направления
  Camera.ForwardVec := GetForwardFromAnglesFP(Camera.ViewAngles.x, Camera.ViewAngles.y);
  Camera.RightVec := GetRightFromAnglesFP(Camera.ViewAngles.x, Camera.ViewAngles.y);

  // Движение
  MoveVec := Vector3Create(0, 0, 0);
  MoveVec.z := Direction[ord(MOVE_FRONT)] - Direction[ord(MOVE_BACK)];
  MoveVec.x := Direction[ord(MOVE_RIGHT)] - Direction[ord(MOVE_LEFT)];

  if MoveVec.z <> 0 then
    Camera.CameraPosition := Vector3Add(Camera.CameraPosition, Vector3Scale(Camera.ForwardVec, MoveVec.z));
  if MoveVec.x <> 0 then
    Camera.CameraPosition := Vector3Add(Camera.CameraPosition, Vector3Scale(Camera.RightVec, MoveVec.x));
  if Direction[ord(MOVE_UP)] <> 0 then
    Camera.CameraPosition.y := Camera.CameraPosition.y + Direction[ord(MOVE_UP)];
  if Direction[ord(MOVE_DOWN)] <> 0 then
    Camera.CameraPosition.y := Camera.CameraPosition.y - Direction[ord(MOVE_DOWN)];

  // Обновляем позицию камеры с учетом высоты глаз и смещения вперед
  Camera.ViewCamera.position := Vector3Add(
    Vector3Add(Camera.CameraPosition, Vector3Create(0, Camera.EyeHeight, 0)),
    Vector3Scale(Camera.ForwardVec, Camera.ForwardOffset)
  );

  // Обновляем поворот камеры через кватернион
  Camera.ViewCamera.rotation := EulerToQuaternionFP(Camera.ViewAngles.x, Camera.ViewAngles.y);
end;

{ Начало 3D режима с камерой }
procedure FPCameraBeginMode3D(var Camera: TFPFirstPersonCamera);
var
  Aspect: single;
  MatView, MatProj: TMatrix;
begin
  Aspect := GetScreenWidth / GetScreenHeight;

  rlDrawRenderBatchActive;

  rlMatrixMode(RL_PROJECTION);
  rlPushMatrix;
  rlLoadIdentity;

  MatProj := R3D_GetCameraProj(Camera.ViewCamera, Aspect);
  rlMultMatrixf(MatrixToFloatV(MatProj).v);

  rlMatrixMode(RL_MODELVIEW);
  rlLoadIdentity;

  MatView := R3D_GetCameraView(Camera.ViewCamera);
  rlMultMatrixf(MatrixToFloatV(MatView).v);

  rlEnableDepthTest;
end;

{ Конец 3D режима }
procedure FPCameraEndMode3D;
begin
  rlMatrixMode(RL_PROJECTION);
  rlPopMatrix;
  rlMatrixMode(RL_MODELVIEW);
  rlLoadIdentity;
end;

{ ======================================== }
{ Функции для управления слоями и отсечением }
{ ======================================== }

procedure FPCameraSetCullMask(var Camera: TFPFirstPersonCamera; Mask: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Mask;
end;

procedure FPCameraEnableLayer(var Camera: TFPFirstPersonCamera; Layer: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Camera.ViewCamera.cullMask or Layer;
end;

procedure FPCameraDisableLayer(var Camera: TFPFirstPersonCamera; Layer: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Camera.ViewCamera.cullMask and not Layer;
end;

procedure FPCameraToggleLayer(var Camera: TFPFirstPersonCamera; Layer: TR3D_Layer);
begin
  Camera.ViewCamera.cullMask := Camera.ViewCamera.cullMask xor Layer;
end;

function FPCameraGetCullMask(var Camera: TFPFirstPersonCamera): TR3D_Layer;
begin
  Result := Camera.ViewCamera.cullMask;
end;

procedure FPCameraSetNearPlane(var Camera: TFPFirstPersonCamera; NearPlane: double);
begin
  Camera.ViewCamera.nearPlane := NearPlane;
  Camera.NearPlane := NearPlane;
end;

procedure FPCameraSetFarPlane(var Camera: TFPFirstPersonCamera; FarPlane: double);
begin
  Camera.ViewCamera.farPlane := FarPlane;
  Camera.FarPlane := FarPlane;
end;

function FPCameraGetNearPlane(var Camera: TFPFirstPersonCamera): double;
begin
  Result := Camera.ViewCamera.nearPlane;
end;

function FPCameraGetFarPlane(var Camera: TFPFirstPersonCamera): double;
begin
  Result := Camera.ViewCamera.farPlane;
end;

end.
