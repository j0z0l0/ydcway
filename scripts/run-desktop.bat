@echo off
chcp 65001 >nul
rem 在电脑上开 ydcway（只用来查看界面，电脑版还不能真正连接）
set "EXE=%~dp0..\apps\client\build\windows\x64\runner\Release\ydcway.exe"
if not exist "%EXE%" (
  echo 还没构建电脑版，先运行：flutter build windows --release
  pause
  exit /b 1
)
start "" "%EXE%"
exit
