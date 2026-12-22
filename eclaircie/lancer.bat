@echo off
chcp 65001 >nul
cd /d "%~dp0"
title Eclaircie
if not exist ".venv\.pret" (
  echo Premiere installation...
  where py >nul 2>nul && (py -3 -m venv .venv) || (python -m venv .venv)
  if not exist ".venv\Scripts\python.exe" goto nopython
  ".venv\Scripts\python.exe" -m pip install -q -r requirements.txt || goto failed
  echo ok> ".venv\.pret"
)
".venv\Scripts\python.exe" -m eclaircie || pause
exit /b

:nopython
echo Python est introuvable. Installe-le depuis https://www.python.org/downloads/ puis relance ce fichier.
pause
exit /b 1

:failed
echo L'installation a echoue. Verifie ta connexion Internet puis relance ce fichier.
pause
exit /b 1
