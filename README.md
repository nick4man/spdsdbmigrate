# PostgreSQL 12 to PostgreSQL 17 Docker Migration

This project provides a complete solution for migrating from a local PostgreSQL 12 installation to PostgreSQL 17 running in Docker containers.

## Overview

The migration process involves:
1. Creating backups of your existing PostgreSQL 12 databases
2. Setting up PostgreSQL 17 in a Docker container
3. Restoring your data to the new PostgreSQL 17 instance
4. Verifying the migration

## Prerequisites

- Windows 10/11 or Windows Server
- Docker Desktop installed and running
- Existing PostgreSQL 12 installation at `C:\Program Files\PostgreSQL\12`
- Administrative privileges for running scripts
- Sufficient disk space (at least 2x your current database size + 2GB)

## Files Description

- `migrate_to_docker.cmd` - Main migration script
- `pre_migration_check.cmd` - Pre-migration validation script
- `docker-compose.yml` - Docker configuration for PostgreSQL 17
- `migrate_pg12_to_pg17.cmd` - Original script (replaced by new solution)

## Quick Start

### Step 1: Pre-Migration Check
Run the pre-migration check to ensure your system is ready:

```cmd
pre_migration_check.cmd
```

This will verify:
- Docker installation and status
- PostgreSQL 12 accessibility
- Port availability (5433)
- Disk space requirements
- Potential compatibility issues

### Step 2: Configure Docker Environment
1. Edit `docker-compose.yml` and update the PostgreSQL password:
   ```yaml
   POSTGRES_PASSWORD: your_secure_password_here
   ```

2. Optionally, adjust other settings like:
   - Port mapping (default: 5433:5432)
   - Memory settings
   - Volume configurations

### Step 3: Run Migration
Execute the main migration script:

```cmd
migrate_to_docker.cmd
```

The script will:
1. Create backups of all databases from PostgreSQL 12
2. Start PostgreSQL 17 Docker container
3. Restore all databases to the new instance
4. Verify the migration

## Migration Process Details

### What Gets Migrated
- All user databases (excluding system templates)
- User accounts and roles
- Permissions and privileges
- Database schemas and data
- Views, functions, and stored procedures

### Directory Structure After Migration
```
project_folder/
├── backups/           # Original backup files
├── dumps/             # SQL dump files
│   ├── globals.sql    # Users, roles, tablespaces
│   ├── database1.sql  # Individual database dumps
│   └── complete_cluster.sql # Full cluster backup
├── migration.log      # Detailed migration log
└── connect_test.cmd   # Quick connection script
```

### Docker Container Details
- **Image**: postgres:17
- **Container Name**: postgres17_migration
- **Host Port**: 5433 (to avoid conflict with existing PostgreSQL 12)
- **Container Port**: 5432
- **Data Volume**: postgres17_data (persistent storage)

## Post-Migration Steps

### 1. Verify Migration
Check that all databases are present:
```cmd
docker exec -it postgres17_migration psql -U postgres -c "\l"
```

### 2. Test Applications
Update your application connection strings:
- **Host**: localhost (or your Docker host IP)
- **Port**: 5433
- **Username**: postgres
- **Password**: (as configured in docker-compose.yml)

### 3. Performance Tuning
Review and adjust PostgreSQL settings in `docker-compose.yml`:
- `shared_buffers` - Typically 25% of system RAM
- `effective_cache_size` - Typically 50-75% of system RAM
- `max_connections` - Based on your application needs

## Container Management

### Start/Stop Container
```cmd
# Start
docker-compose up -d

# Stop
docker-compose down

# Restart
docker-compose restart
```

### View Logs
```cmd
docker logs postgres17_migration
```

### Connect to Database
```cmd
# Quick connection (created by migration script)
connect_test.cmd

# Direct connection
docker exec -it postgres17_migration psql -U postgres
```

### Backup New Installation
```cmd
# Create backup of specific database
docker exec postgres17_migration pg_dump -U postgres -d your_database > backup.sql

# Create full cluster backup
docker exec postgres17_migration pg_dumpall -U postgres > full_backup.sql
```

## Troubleshooting

### Common Issues

1. **Docker not running**
   - Start Docker Desktop
   - Wait for Docker to be fully initialized

2. **Port 5433 already in use**
   - Change port in docker-compose.yml
   - Update connection strings accordingly

3. **PostgreSQL 12 connection failed**
   - Ensure PostgreSQL 12 service is running
   - Verify user permissions
   - Check firewall settings

4. **Migration warnings in log**
   - Review migration.log for details
   - Most warnings are non-critical (version differences)
   - Test functionality in new environment

5. **Container won't start**
   - Check Docker logs: `docker logs postgres17_migration`
   - Verify docker-compose.yml syntax
   - Ensure sufficient system resources

### Performance Issues
If you experience slow performance:

1. **Increase Docker resources**
   - Docker Desktop → Settings → Resources
   - Allocate more CPU and memory

2. **Tune PostgreSQL settings**
   - Adjust memory parameters in docker-compose.yml
   - Consider enabling more extensions

3. **Optimize queries**
   - PostgreSQL 17 may have different query planner behavior
   - Update statistics: `ANALYZE;`
   - Consider rebuilding indexes

### Compatibility Issues

**Common PostgreSQL 12 → 17 Changes:**
- Some deprecated functions removed
- Changed default configurations
- Updated extension versions
- Modified authentication methods

**Solutions:**
- Review application code for deprecated functions
- Update extensions to compatible versions
- Adjust configuration as needed

## Rollback Strategy

If you need to rollback to PostgreSQL 12:

1. **Keep your original PostgreSQL 12 installation intact** during testing
2. **Backup the new PostgreSQL 17 data** if needed:
   ```cmd
   docker exec postgres17_migration pg_dumpall -U postgres > rollback_backup.sql
   ```
3. **Stop the Docker container**:
   ```cmd
   docker-compose down
   ```
4. **Restart PostgreSQL 12 service** if stopped

## Security Considerations

1. **Change default passwords** in docker-compose.yml
2. **Limit network exposure** - consider removing port mapping for internal use
3. **Use environment files** for sensitive configurations
4. **Regular backups** - set up automated backup routine
5. **Update images regularly** - keep PostgreSQL version current

## Advanced Configuration

### Environment Variables
Create `.env` file for sensitive data:
```env
POSTGRES_PASSWORD=your_secure_password
POSTGRES_DB=your_default_db
```

### Custom Configuration
Mount custom postgresql.conf:
```yaml
volumes:
  - ./custom-postgresql.conf:/etc/postgresql/postgresql.conf
```

### SSL Configuration
For production environments, consider enabling SSL:
```yaml
environment:
  - POSTGRES_INITDB_ARGS=--auth-host=scram-sha-256
volumes:
  - ./certs:/var/lib/postgresql/certs
```

## Support

For issues or questions:
1. Check the migration log file for detailed error information
2. Review Docker container logs
3. Consult PostgreSQL 17 documentation for version-specific changes
4. Test thoroughly in development environment before production migration

---

**Important**: Always test this migration process in a development environment before applying to production systems. Keep backups of your original PostgreSQL 12 data until you're confident the migration is successful.