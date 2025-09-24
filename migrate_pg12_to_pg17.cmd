@echo off
echo Starting PostgreSQL 12 to 17 migration...
set OLD_VERSION=12
set NEW_VERSION=17
set OLD_DATA_DIR=C:\Program Files\PostgreSQL\12\data
set NEW_DATA_DIR=C:\Program Files\PostgreSQL\17\data
set OLD_BIN_DIR=C:\Program Files\PostgreSQL\12\bin
set NEW_BIN_DIR=C:\Program Files\PostgreSQL\17\bin
echo Stopping PostgreSQL services...
net stop postgresql-x64-12
net stop postgresql-x64-17
echo Running pg_upgrade...
cd /d "%NEW_BIN_DIR%"
pg_upgrade.exe --old-datadir="%OLD_DATA_DIR%" --new-datadir="%NEW_DATA_DIR%" --old-bindir="%OLD_BIN_DIR%" --new-bindir="%NEW_BIN_DIR%" --username=postgres --check
echo Migration complete. Review logs before starting new version.
pause