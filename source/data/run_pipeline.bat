@echo off
chcp 65001 >nul
cd /d C:\Users\SSAFY\Desktop\onlytoday-pipeline\data
call C:\Users\SSAFY\Desktop\onlytoday-pipeline\.venv\Scripts\activate.bat
set PYTHONIOENCODING=utf-8
python main.py >> logs\pipeline_%date:~0,4%%date:~5,2%%date:~8,2%.log 2>&1