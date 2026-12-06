# JDBC Sample Data Source

## Usage

```bash
docker compose up -d --build
```

## To run

To open the Postgres CLI for direct SQL querying:
```bash
docker exec -it example_postgresdb psql -h localhost -U sample -d example_jdbc 
```
