@echo off
setlocal enabledelayedexpansion

echo ===============================================
echo PostgreSQL Docker Migration Cleanup Script
echo ===============================================
echo.

REM Configuration
set DOCKER_CONTAINER=postgres17_migration
set DOCKER_COMPOSE_FILE=%~dp0docker-compose.yml
set BACKUP_DIR=%~dp0backups
set DUMPS_DIR=%~dp0dumps
set CLEANUP_LOG=%~dp0cleanup.log

echo [%date% %time%] Starting cleanup process... > "%CLEANUP_LOG%"

echo WARNING: This script will remove the PostgreSQL 17 Docker container
echo and all associated data. Make sure you have backups if needed!
echo.

set /p confirm="Are you sure you want to proceed? (yes/no): "
if /i "!confirm!" neq "yes" (
    echo Operation cancelled by user.
    pause
    exit /b 0
)

echo.
echo Step 1: Stopping and removing Docker containers...
echo ==================================================

REM Stop and remove the container
echo Stopping container...
docker stop %DOCKER_CONTAINER% >> "%CLEANUP_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Container stopped successfully
) else (
    echo   ⚠ Container may not be running (this is normal)
)

echo Removing container...
docker rm %DOCKER_CONTAINER% >> "%CLEANUP_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Container removed successfully
) else (
    echo   ⚠ Container may not exist (this is normal)
)

REM Remove Docker Compose setup
echo Stopping Docker Compose services...
if exist "%DOCKER_COMPOSE_FILE%" (
    docker-compose -f "%DOCKER_COMPOSE_FILE%" down -v >> "%CLEANUP_LOG%" 2>&1
    if !errorlevel! equ 0 (
        echo   ✓ Docker Compose services stopped and removed
    ) else (
        echo   ⚠ Docker Compose cleanup completed with warnings
    )
) else (
    echo   ⚠ docker-compose.yml not found
)

echo.
echo Step 2: Docker volume cleanup...
echo ================================

REM Remove Docker volumes
echo Removing PostgreSQL 17 data volume...
docker volume rm postgres17_data >> "%CLEANUP_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Data volume removed successfully
) else (
    echo   ⚠ Volume may not exist or be in use (check manually)
)

REM List remaining volumes (for verification)
echo Checking for remaining related volumes...
docker volume ls | findstr postgres >> "%CLEANUP_LOG%" 2>&1

echo.
echo Step 3: Network cleanup...
echo ==========================

REM Remove custom networks
echo Removing custom network...
docker network rm postgres17_network >> "%CLEANUP_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ✓ Custom network removed successfully
) else (
    echo   ⚠ Network may not exist (this is normal)
)

echo.
echo Step 4: Optional - File cleanup...
echo ==================================

echo Do you want to remove migration files? This includes:
echo   - Backup files (%BACKUP_DIR%)
echo   - SQL dumps (%DUMPS_DIR%)
echo   - Log files (*.log)
echo   - Generated scripts (connect_test.cmd)
echo.
set /p cleanup_files="Remove migration files? (yes/no): "

if /i "!cleanup_files!" equ "yes" (
    echo Removing backup directory...
    if exist "%BACKUP_DIR%" (
        rmdir /s /q "%BACKUP_DIR%" >> "%CLEANUP_LOG%" 2>&1
        if !errorlevel! equ 0 (
            echo   ✓ Backup directory removed
        ) else (
            echo   ✗ Failed to remove backup directory
        )
    ) else (
        echo   ⚠ Backup directory not found
    )

    echo Removing dumps directory...
    if exist "%DUMPS_DIR%" (
        rmdir /s /q "%DUMPS_DIR%" >> "%CLEANUP_LOG%" 2>&1
        if !errorlevel! equ 0 (
            echo   ✓ Dumps directory removed
        ) else (
            echo   ✗ Failed to remove dumps directory
        )
    ) else (
        echo   ⚠ Dumps directory not found
    )

    echo Removing log files...
    del "%~dp0*.log" >> "%CLEANUP_LOG%" 2>&1
    echo   ✓ Log files removed

    echo Removing generated scripts...
    if exist "%~dp0connect_test.cmd" del "%~dp0connect_test.cmd" >> "%CLEANUP_LOG%" 2>&1
    echo   ✓ Generated scripts removed
) else (
    echo Migration files preserved for future reference.
)

echo.
echo Step 5: Docker image cleanup (optional)...
echo ==========================================

echo Do you want to remove the PostgreSQL 17 Docker image?
echo This will free disk space but require re-download if needed later.
echo.
set /p remove_image="Remove PostgreSQL 17 image? (yes/no): "

if /i "!remove_image!" equ "yes" (
    echo Removing PostgreSQL 17 image...
    docker rmi postgres:17 >> "%CLEANUP_LOG%" 2>&1
    if !errorlevel! equ 0 (
        echo   ✓ PostgreSQL 17 image removed successfully
    ) else (
        echo   ⚠ Image may be in use by other containers or not exist
    )
) else (
    echo PostgreSQL 17 image preserved.
)

echo.
echo Step 6: System verification...
echo ==============================

REM Check for any remaining Docker resources
echo Checking for remaining PostgreSQL containers...
docker ps -a | findstr postgres | findstr postgres17_migration >> "%CLEANUP_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ⚠ Some PostgreSQL containers may still exist
    echo   Run 'docker ps -a' to check manually
) else (
    echo   ✓ No migration containers found
)

echo Checking for remaining volumes...
docker volume ls | findstr postgres17 >> "%CLEANUP_LOG%" 2>&1
if !errorlevel! equ 0 (
    echo   ⚠ Some related volumes may still exist
    echo   Run 'docker volume ls' to check manually
) else (
    echo   ✓ No related volumes found
)

REM Check if PostgreSQL 12 is still accessible (if user wants to rollback)
echo.
echo Checking PostgreSQL 12 accessibility...
set OLD_PG_BIN=C:\Program Files\PostgreSQL\12\bin
if exist "%OLD_PG_BIN%\pg_isready.exe" (
    "%OLD_PG_BIN%\pg_isready.exe" -U postgres >nul 2>&1
    if !errorlevel! equ 0 (
        echo   ✓ PostgreSQL 12 is accessible for rollback if needed
    ) else (
        echo   ⚠ PostgreSQL 12 service may not be running
        echo   Start the service if you need to use PostgreSQL 12
    )
) else (
    echo   ⚠ PostgreSQL 12 installation not found
)

echo.
echo ===============================================
echo Cleanup completed successfully!
echo ===============================================
echo.

echo Summary of actions performed:
echo ✓ Docker containers stopped and removed
echo ✓ Docker volumes cleaned up
echo ✓ Docker networks cleaned up
if /i "!cleanup_files!" equ "yes" (
    echo ✓ Migration files removed
) else (
    echo ⚠ Migration files preserved
)
if /i "!remove_image!" equ "yes" (
    echo ✓ Docker image removed
) else (
    echo ⚠ Docker image preserved
)
echo.

echo Next steps:
if /i "!cleanup_files!" neq "yes" (
    echo 1. Migration files are preserved in case you need them
)
echo 2. If you want to retry migration, run migrate_to_docker.cmd again
echo 3. If rolling back, ensure PostgreSQL 12 service is running
echo 4. Check 'docker ps -a' and 'docker volume ls' to verify cleanup
echo.

echo Cleanup log saved to: %CLEANUP_LOG%

REM Create a simple verification script
echo @echo off > verify_cleanup.cmd
echo echo Verifying cleanup... >> verify_cleanup.cmd
echo docker ps -a ^| findstr postgres >> verify_cleanup.cmd
echo docker volume ls ^| findstr postgres >> verify_cleanup.cmd
echo docker images ^| findstr postgres >> verify_cleanup.cmd
echo echo. >> verify_cleanup.cmd
echo echo If no postgres-related items are shown above, cleanup was successful. >> verify_cleanup.cmd
echo echo Use this script to verify the cleanup was complete >> verify_cleanup.cmd

echo [%date% %time%] Cleanup process completed >> "%CLEANUP_LOG%"

pause
