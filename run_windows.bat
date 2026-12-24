@echo off
chcp 65001 > nul
title Bonita Pharm ERP
echo Starting Bonita Pharm PWA on http://localhost:8080 ...
start "" "http://localhost:8080"
python -m http.server 8080 || py -m http.server 8080
pause
