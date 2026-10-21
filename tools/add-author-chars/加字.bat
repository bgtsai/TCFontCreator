@echo off
rem 作者保留清單加字工具（雙擊執行）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Add-AuthorChars.ps1" %*
