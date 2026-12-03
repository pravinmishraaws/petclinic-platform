# Database Initialization Strategy (PETPLAT-24)

## Decision

**Spring auto-initialization** (`spring.sql.init.mode=always` with the `mysql` profile). No manual SQL runs and no migration tool.

Terraform creates the RDS instance **and the empty `petclinic` database** (`db_name = "petclinic"` in `terraform/modules/rds`). The services then create their own tables on first start by running the `schema.sql` and `data.sql` bundled in each service JAR.

Why this approach:
- All scripts use `CREATE TABLE IF NOT EXISTS`, so re-running on every pod start is safe.
- Nothing extra to operate for a learning project. The trade-off is that schema changes ship with the application, with no versioning or rollback. Real production systems use Flyway or Liquibase.
- `data.sql` seed rows are inserted on every start. If the app repo's seed inserts are not idempotent, the pods restarting can duplicate the rows. Check this during PETPLAT-26 verification.

## One shared database

customers, visits and vets all use the single `petclinic` database. This is required, not a convenience: `visits.pet_id` has a foreign key to `pets.id`, and `pets` belongs to the customers service.

## Schema scripts (7 tables)

Source (read-only app repo): `spring-petclinic-<service>/src/main/resources/db/mysql/{schema,data}.sql`

| Service | Tables | Depends on |
|---------|--------|-----------|
| customers-service | `types`, `owners`, `pets` | none |
| vets-service | `vets`, `specialties`, `vet_specialties` | none |
| visits-service | `visits` | `pets` (customers) |

## Initialization order

1. **customers-service** first. It creates `pets`.
2. **vets-service**. It is independent and can start at any point.
3. **visits-service** after customers. Creating `visits` fails with a foreign-key error if `pets` does not exist yet.

The order is enforced by deploying customers-service before visits-service (ArgoCD sync waves or a readiness check). If visits starts first, it crash-loops until `pets` exists, then recovers on its own.

## Connection string (for K8s ConfigMaps)

```
jdbc:mysql://<rds-endpoint>:3306/petclinic
```

The endpoint comes from the Terraform output `rds_endpoint` (hostname only, no port). Example:

```
jdbc:mysql://petclinic-dev-mysql.abc123.eu-central-1.rds.amazonaws.com:3306/petclinic
```

| Setting | Where it comes from |
|---------|--------------------|
| `SPRING_PROFILES_ACTIVE` | `docker,mysql` for the three DB services |
| `SPRING_DATASOURCE_URL` | ConfigMap (non-secret), built from `rds_endpoint` |
| `SPRING_DATASOURCE_USERNAME` | ExternalSecret, key `username` of `petclinic/<env>/rds-credentials` |
| `SPRING_DATASOURCE_PASSWORD` | ExternalSecret, key `password` of `petclinic/<env>/rds-credentials` |

## Verification (done in PETPLAT-26)

From a pod in the cluster, using the credentials from Secrets Manager:

```bash
kubectl run mysql-client --rm -it --restart=Never --image=mysql:8.0 -- \
  mysql -h <rds-endpoint> -u petclinic -p -e "USE petclinic; SHOW TABLES;"
```

Expected after all three services have started: `owners, pets, specialties, types, vet_specialties, vets, visits`.
