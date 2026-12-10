#!/usr/bin/env python3
"""Connect to the petclinic RDS MySQL instance and run a quick sanity check.

Credentials are read from AWS Secrets Manager (petclinic/<env>/rds-credentials),
so no password is ever passed on the command line or stored on disk.

The instance is private (publicly_accessible = false) and its security group only
allows MySQL from the EKS nodes. Run this from inside the cluster, or from your
laptop through a tunnel and point --host/--port at the tunnel, e.g.:

    kubectl run mysql-tunnel --image=alpine/socat --restart=Never -- \
        tcp-listen:3306,fork,reuseaddr tcp-connect:<rds-endpoint>:3306
    kubectl port-forward pod/mysql-tunnel 3306:3306
    python scripts/rds_connect.py --env dev --host 127.0.0.1

Requires: pip install boto3 pymysql
"""
import argparse
import json
import sys

import boto3
import pymysql


def get_credentials(env: str, region: str) -> dict:
    sm = boto3.client("secretsmanager", region_name=region)
    secret = sm.get_secret_value(SecretId=f"petclinic/{env}/rds-credentials")
    return json.loads(secret["SecretString"])


def get_endpoint(env: str, region: str) -> tuple[str, int]:
    rds = boto3.client("rds", region_name=region)
    db = rds.describe_db_instances(DBInstanceIdentifier=f"petclinic-{env}-mysql")["DBInstances"][0]
    return db["Endpoint"]["Address"], db["Endpoint"]["Port"]


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--env", default="dev", choices=["dev", "prod"])
    p.add_argument("--region", default="eu-central-1")
    p.add_argument("--host", help="Override host (e.g. 127.0.0.1 when using a tunnel)")
    p.add_argument("--port", type=int, help="Override port")
    p.add_argument("--database", default="petclinic")
    p.add_argument("--timeout", type=int, default=10, help="Connect timeout in seconds")
    args = p.parse_args()

    creds = get_credentials(args.env, args.region)
    host, port = get_endpoint(args.env, args.region)
    host = args.host or host
    port = args.port or port

    print(f"Connecting to {host}:{port} as {creds['username']} (db={args.database}) ...")
    try:
        conn = pymysql.connect(
            host=host,
            port=port,
            user=creds["username"],
            password=creds["password"],
            database=args.database,
            connect_timeout=args.timeout,
            charset="utf8mb4",
        )
    except pymysql.err.OperationalError as e:
        print(f"Connection failed: {e}", file=sys.stderr)
        print("Hint: the RDS instance is private; use a tunnel or run inside the VPC.", file=sys.stderr)
        return 1

    with conn, conn.cursor() as cur:
        cur.execute("SELECT VERSION(), CURRENT_USER(), @@character_set_server")
        print("Server:", cur.fetchone())
        cur.execute("SHOW TABLES")
        tables = [r[0] for r in cur.fetchall()]
        print(f"Tables in {args.database}: {tables or '(none yet)'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
