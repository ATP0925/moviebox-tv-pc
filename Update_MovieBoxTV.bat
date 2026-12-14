@echo off
title MovieBox TV - 1-Click Updater
color 0B
cls
echo ======================================================================
echo   MovieBox TV - Updating to Latest Version (Ad-Block + Controls)...
echo ======================================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/ATP0925/moviebox-tv-pc/main/install.ps1 | iex"
