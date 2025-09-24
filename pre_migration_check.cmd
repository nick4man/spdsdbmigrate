@echo off
setlocal enabledelayedexpansion

echo ===============================================
echo Pre-Migration Check for PostgreSQL 12 to 17
echo ===============================================
echo.

REM Configuration
set OLD_PG_PATH=C:\Program Files\PostgreSQL\12
set OLD_PG_BIN=%OLD_PG_PATH%\bin
set OLD_PG_DATA=%OLD_PG_PATH%\data
set CHECK_LOG=%~dp0pre_migration_check.log

echo [%date% %time%] Starting pre-migration check... > "%CHECK_LOG%"
echo Starting pre-migration assessment...
echo.

REM Initialize counters
set /a ERRORS=0
set /a WARNINGS=0

echo ===== SYSTEM CHECKS =====

REM Check if Docker is installed and running
echo Checking Docker installation...
docker version >nul 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Docker is installed and running
    docker version >> "%CHECK_LOG%" 2>&1
) else (
    echo   ✗ Docker is not running or not installed
    echo   ERROR: Docker Desktop must be installed and running
    set /a ERRORS+=1
)

REM Check Docker Compose
echo Checking Docker Compose...
docker-compose version >nul 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Docker Compose is available
    docker-compose version >> "%CHECK_LOG%" 2>&1
) else (
    echo   ✗ Docker Compose not found
    echo   ERROR: Docker Compose is required for this migration
    set /a ERRORS+=1
)

REM Check available disk space
echo Checking available disk space...
for /f "tokens=3" %%i in ('dir /-c %~dp0 ^| find "bytes free"') do set FREE_SPACE=%%i
set FREE_SPACE=%FREE_SPACE:,=%
set /a FREE_SPACE_GB=!FREE_SPACE! / 1024 / 1024 / 1024
if !FREE_SPACE_GB! geq 5 (
    echo   ✓ Sufficient disk space available: !FREE_SPACE_GB! GB
) else (
    echo   ⚠ Warning: Low disk space: !FREE_SPACE_GB! GB
    echo   WARNING: Recommend at least 5GB free space for migration
    set /a WARNINGS+=1
)

echo.
echo ===== POSTGRESQL 12 CHECKS =====

REM Check PostgreSQL 12 installation
echo Checking PostgreSQL 12 installation...
if exist "%OLD_PG_BIN%\pg_dump.exe" (
    echo   ✓ PostgreSQL 12 binaries found
    "%OLD_PG_BIN%\pg_dump.exe" --version >> "%CHECK_LOG%" 2>&1
) else (
    echo   ✗ PostgreSQL 12 installation not found at %OLD_PG_PATH%
    echo   ERROR: Cannot locate PostgreSQL 12 installation
    set /a ERRORS+=1
    goto :skip_pg12_checks
)

REM Check if PostgreSQL 12 service is running
echo Checking PostgreSQL 12 service status...
sc query postgresql-x64-12 >nul 2>&1
if !errorlevel! equ 0 (
    for /f "tokens=4" %%i in ('sc query postgresql-x64-12 ^| find "STATE"') do set SERVICE_STATE=%%i
    if "!SERVICE_STATE!" equ "RUNNING" (
        echo   ✓ PostgreSQL 12 service is running
    ) else (
        echo   ⚠ PostgreSQL 12 service is not running
        echo   WARNING: Service must be running for migration
        set /a WARNINGS+=1
    )
) else (
    echo   ⚠ PostgreSQL 12 service not found or not accessible
    echo   WARNING: Cannot verify service status
    set /a WARNINGS+=1
)

REM Test connection to PostgreSQL 12
echo Testing connection to PostgreSQL 12...
"%OLD_PG_BIN%\pg_isready.exe" -U postgres >nul 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Can connect to PostgreSQL 12
) else (
    echo   ✗ Cannot connect to PostgreSQL 12
    echo   ERROR: Verify PostgreSQL 12 is running and accessible
    set /a ERRORS+=1
    goto :skip_db_analysis
)

REM Get database list and sizes
echo Analyzing databases...
"%OLD_PG_BIN%\psql.exe" -U postgres -t -c "SELECT datname FROM pg_database WHERE datistemplate = false AND datname != 'postgres';" > temp_db_list.txt 2>nul
if !errorlevel! equ 0 (
    set /a DB_COUNT=0
    for /f "tokens=*" %%i in (temp_db_list.txt) do (
        set db_name=%%i
        set db_name=!db_name: =!
        if "!db_name!" neq "" (
            set /a DB_COUNT+=1
            echo   Found database: !db_name!
        )
    )
    del temp_db_list.txt >nul 2>&1
    echo   ✓ Found !DB_COUNT! user databases
) else (
    echo   ✗ Cannot query database list
    echo   ERROR: Unable to access database information
    set /a ERRORS+=1
)

REM Check database sizes
echo Checking database sizes...
"%OLD_PG_BIN%\psql.exe" -U postgres -c "SELECT datname, pg_size_pretty(pg_database_size(datname)) as size FROM pg_database WHERE datistemplate = false;" >> "%CHECK_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Database size information logged
) else (
    echo   ⚠ Cannot get database size information
    set /a WARNINGS+=1
)

:skip_db_analysis

REM Check for potential compatibility issues
echo Checking for potential compatibility issues...

REM Check PostgreSQL version details
for /f "tokens=*" %%i in ('"%OLD_PG_BIN%\postgres.exe" --version 2^>nul') do (
    echo   Current version: %%i
    echo   Current version: %%i >> "%CHECK_LOG%"
)

REM Check for deprecated features (common issues from PG12 to PG17)
echo Checking for deprecated features...
"%OLD_PG_BIN%\psql.exe" -U postgres -c "SELECT count(*) as deprecated_functions FROM pg_proc WHERE proname IN ('ts_rewrite', 'tsearch2') OR proname LIKE '%_deprecated%';" >> "%CHECK_LOG%" 2>&1

REM Check for non-standard extensions
echo Checking installed extensions...
"%OLD_PG_BIN%\psql.exe" -U postgres -c "SELECT extname, extversion FROM pg_extension;" >> "%CHECK_LOG%" 2>&1

:skip_pg12_checks

echo.
echo ===== PORT AVAILABILITY CHECK =====

REM Check if port 5433 is available (default for Docker PostgreSQL 17)
echo Checking port availability (5433)...
netstat -an | find ":5433 " >nul 2>&1
if !errorlevel! equ 0 (
    echo   ⚠ Port 5433 is already in use
    echo   WARNING: You may need to change the port in docker-compose.yml
    set /a WARNINGS+=1
    netstat -an | find ":5433 " >> "%CHECK_LOG%"
) else (
    echo   ✓ Port 5433 is available
)

echo.
echo ===== DOCKER RESOURCE CHECK =====

REM Check if postgres:17 image is available
echo Checking PostgreSQL 17 Docker image...
docker images postgres:17 --format "table {{.Repository}}:{{.Tag}}" | find "postgres:17" >nul 2>&1
if !errorlevel! equ 0 (
    echo   ✓ PostgreSQL 17 image is available locally
) else (
    echo   ⚠ PostgreSQL 17 image not found locally
    echo   INFO: Image will be downloaded during migration (may take time)
    set /a WARNINGS+=1
)

REM Check Docker resources
echo Checking Docker system resources...
docker system df >> "%CHECK_LOG%" 2>&1
echo   ✓ Docker system information logged

echo.
echo ===== BACKUP SPACE ESTIMATION =====

REM Estimate backup space requirements
if exist "%OLD_PG_BIN%\pg_dump.exe" (
    echo Estimating backup space requirements...
    for /f "tokens=*" %%i in ('"%OLD_PG_BIN%\psql.exe" -U postgres -t -c "SELECT pg_size_pretty(sum(pg_database_size(datname))) FROM pg_database WHERE datistemplate = false;" 2^>nul') do (
        set total_size=%%i
        set total_size=!total_size: =!
        if "!total_size!" neq "" (
            echo   Estimated total database size: !total_size!
            echo   Recommended free space: Double the database size plus 2GB
        )
    )
)

echo.
echo ===== SUMMARY =====
echo Errors found: !ERRORS!
echo Warnings found: !WARNINGS!
echo.

if !ERRORS! equ 0 (
    if !WARNINGS! equ 0 (
        echo ✅ READY FOR MIGRATION
        echo All checks passed successfully. You can proceed with the migration.
    ) else (
        echo ⚠️  READY WITH WARNINGS
        echo Migration can proceed, but please review the warnings above.
        echo Check the log file for detailed information: %CHECK_LOG%
    )
) else (
    echo ❌ NOT READY FOR MIGRATION
    echo Please fix the errors above before proceeding with migration.
    echo Check the log file for detailed information: %CHECK_LOG%
)

echo.
echo Detailed check results saved to: %CHECK_LOG%
echo.
echo Next steps if ready:
echo 1. Review docker-compose.yml configuration
echo 2. Update password in docker-compose.yml
echo 3. Run migrate_to_docker.cmd to start migration
echo.

pause
