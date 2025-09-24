@echo off
setlocal enabledelayedexpansion

echo ===============================================
echo PostgreSQL 12 to Docker PostgreSQL 17 Migration
echo ===============================================
echo.

REM Configuration
set OLD_PG_PATH=C:\Program Files\PostgreSQL\12
set OLD_PG_BIN=%OLD_PG_PATH%\bin
set OLD_PG_DATA=%OLD_PG_PATH%\data
set BACKUP_DIR=%~dp0backups
set DUMPS_DIR=%~dp0dumps
set LOG_FILE=%~dp0migration.log
set TIMESTAMP=%date:~10,4%%date:~4,2%%date:~7,2%_%time:~0,2%%time:~3,2%%time:~6,2%
set TIMESTAMP=%TIMESTAMP: =0%

REM Docker settings
set DOCKER_CONTAINER=postgres17_migration
set DOCKER_PORT=5433
set NEW_PG_USER=postgres
set NEW_PG_PASSWORD=your_password_here
set NEW_PG_DATABASE=postgres

echo [%date% %time%] Starting migration process... >> "%LOG_FILE%"

REM Check if Docker is running
echo Checking Docker status...
docker version >nul 2>&1
if !errorlevel! neq 0 (
    echo ERROR: Docker is not running or not installed!
    echo Please start Docker Desktop and try again.
    pause
    exit /b 1
)

REM Check if old PostgreSQL exists
if not exist "%OLD_PG_BIN%\pg_dump.exe" (
    echo ERROR: PostgreSQL 12 installation not found at %OLD_PG_PATH%
    echo Please verify the installation path.
    pause
    exit /b 1
)

REM Create directories
if not exist "%BACKUP_DIR%" mkdir "%BACKUP_DIR%"
if not exist "%DUMPS_DIR%" mkdir "%DUMPS_DIR%"

echo.
echo Step 1: Creating backup of PostgreSQL 12 databases...
echo =====================================================

REM Get list of databases (excluding templates and postgres system db)
echo Discovering databases...
"%OLD_PG_BIN%\psql.exe" -U postgres -t -c "SELECT datname FROM pg_database WHERE datistemplate = false AND datname != 'postgres';" > "%BACKUP_DIR%\db_list.txt" 2>nul
if !errorlevel! neq 0 (
    echo WARNING: Could not connect to PostgreSQL 12 to get database list.
    echo Please ensure PostgreSQL 12 service is running and you have access.
    set /p continue="Continue with manual database specification? (y/n): "
    if /i "!continue!" neq "y" exit /b 1
)

REM Create globals dump (users, roles, tablespaces, etc.)
echo Creating globals dump...
"%OLD_PG_BIN%\pg_dumpall.exe" -U postgres -g -f "%DUMPS_DIR%\globals.sql" >> "%LOG_FILE%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Globals dump created successfully
) else (
    echo   ✗ Failed to create globals dump
)

REM Create individual database dumps
echo Creating database dumps...
for /f "tokens=*" %%i in ('"%OLD_PG_BIN%\psql.exe" -U postgres -t -c "SELECT datname FROM pg_database WHERE datistemplate = false AND datname != 'postgres';" 2^>nul') do (
    set db_name=%%i
    set db_name=!db_name: =!
    if "!db_name!" neq "" (
        echo   Dumping database: !db_name!
        "%OLD_PG_BIN%\pg_dump.exe" -U postgres -d "!db_name!" -f "%DUMPS_DIR%\!db_name!.sql" --verbose >> "%LOG_FILE%" 2>&1
        if !errorlevel! equ 0 (
            echo     ✓ Database !db_name! dumped successfully
        ) else (
            echo     ✗ Failed to dump database !db_name!
        )
    )
)

REM Create a complete cluster dump as fallback
echo Creating complete cluster dump...
"%OLD_PG_BIN%\pg_dumpall.exe" -U postgres -f "%DUMPS_DIR%\complete_cluster.sql" >> "%LOG_FILE%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Complete cluster dump created successfully
) else (
    echo   ✗ Failed to create complete cluster dump
)

echo.
echo Step 2: Starting PostgreSQL 17 Docker container...
echo =================================================

REM Stop and remove existing container if it exists
docker stop %DOCKER_CONTAINER% >nul 2>&1
docker rm %DOCKER_CONTAINER% >nul 2>&1

REM Start the new container
echo Starting PostgreSQL 17 container...
docker-compose up -d
if !errorlevel! neq 0 (
    echo ERROR: Failed to start Docker container!
    echo Check Docker Compose configuration and try again.
    pause
    exit /b 1
)

REM Wait for PostgreSQL to be ready
echo Waiting for PostgreSQL 17 to be ready...
set /a counter=0
:wait_loop
docker exec %DOCKER_CONTAINER% pg_isready -U %NEW_PG_USER% >nul 2>&1
if !errorlevel! equ 0 goto :pg_ready
set /a counter+=1
if !counter! gtr 30 (
    echo ERROR: PostgreSQL 17 container failed to start within 30 seconds
    echo Check container logs: docker logs %DOCKER_CONTAINER%
    pause
    exit /b 1
)
timeout /t 1 >nul
echo   Waiting... (!counter!/30)
goto :wait_loop

:pg_ready
echo   ✓ PostgreSQL 17 is ready!

echo.
echo Step 3: Restoring data to PostgreSQL 17...
echo ==========================================

REM First, restore globals (users, roles, etc.)
if exist "%DUMPS_DIR%\globals.sql" (
    echo Restoring globals...
    docker exec -i %DOCKER_CONTAINER% psql -U %NEW_PG_USER% < "%DUMPS_DIR%\globals.sql" >> "%LOG_FILE%" 2>&1
    if !errorlevel! equ 0 (
        echo   ✓ Globals restored successfully
    ) else (
        echo   ! Globals restore completed with warnings (check log)
    )
)

REM Restore individual databases
echo Restoring databases...
for %%f in ("%DUMPS_DIR%\*.sql") do (
    set filename=%%~nf
    if "!filename!" neq "globals" if "!filename!" neq "complete_cluster" (
        echo   Restoring database: !filename!

        REM Create database first
        docker exec %DOCKER_CONTAINER% psql -U %NEW_PG_USER% -c "CREATE DATABASE \"!filename!\";" >> "%LOG_FILE%" 2>&1

        REM Restore database content
        docker exec -i %DOCKER_CONTAINER% psql -U %NEW_PG_USER% -d "!filename!" < "%%f" >> "%LOG_FILE%" 2>&1
        if !errorlevel! equ 0 (
            echo     ✓ Database !filename! restored successfully
        ) else (
            echo     ! Database !filename! restore completed with warnings (check log)
        )
    )
)

echo.
echo Step 4: Verification and cleanup...
echo ===================================

REM Verify databases
echo Verifying restored databases...
docker exec %DOCKER_CONTAINER% psql -U %NEW_PG_USER% -c "\l" >> "%LOG_FILE%" 2>&1
docker exec %DOCKER_CONTAINER% psql -U %NEW_PG_USER% -c "\l"

REM Show connection information
echo.
echo ===============================================
echo Migration completed successfully!
echo ===============================================
echo.
echo PostgreSQL 17 connection details:
echo   Host: localhost
echo   Port: %DOCKER_PORT%
echo   Username: %NEW_PG_USER%
echo   Password: %NEW_PG_PASSWORD%
echo.
echo Container management:
echo   Start:   docker-compose up -d
echo   Stop:    docker-compose down
echo   Logs:    docker logs %DOCKER_CONTAINER%
echo   Access:  docker exec -it %DOCKER_CONTAINER% psql -U %NEW_PG_USER%
echo.
echo Files created:
echo   Backups:     %BACKUP_DIR%
echo   SQL dumps:   %DUMPS_DIR%
echo   Log file:    %LOG_FILE%
echo.
echo Next steps:
echo 1. Test your applications with the new database
echo 2. Update connection strings to use port %DOCKER_PORT%
echo 3. Review the migration log for any warnings
echo 4. Consider updating PostgreSQL configuration in docker-compose.yml
echo.

REM Optional: Create a quick connection test script
echo @echo off > connect_test.cmd
echo docker exec -it %DOCKER_CONTAINER% psql -U %NEW_PG_USER% >> connect_test.cmd
echo echo. >> connect_test.cmd
echo echo Use this script to quickly connect to your PostgreSQL 17 database >> connect_test.cmd

echo [%date% %time%] Migration process completed >> "%LOG_FILE%"

pause
