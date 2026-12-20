# Payment Record Project

This project includes a local full-stack demo built with:

- Flutter web frontend for the form and table
- ASP.NET Core Web API backend
- Oracle-ready schema and repository code

## Quick start

1. Start the backend:
   ```bash
   cd PaymentRecordApi
   dotnet run --urls http://localhost:5000
   ```

2. Start the Flutter web app:
   ```bash
   cd payment_record_app
   flutter run -d web-server --web-port 3000 --web-hostname 0.0.0.0
   ```

3. Open the app in a browser at:
   ```text
   http://localhost:3000
   ```

## Oracle database

The repository code is prepared for Oracle using the `Oracle.ManagedDataAccess.Core` package.

Schema SQL is located at:
```text
database/oracle_schema.sql
```

The connection string should be configured in `PaymentRecordApi/appsettings.Development.json`:
```json
{
  "ConnectionStrings": {
    "OracleDb": "User Id=system;Password=OraclePass123;Data Source=localhost:1521/FREEPDB1;"
  },
  "UseOracleDb": true
}
```

If you want to start an Oracle database locally, use Docker:
```bash
docker run -d --name oracle-free \
  -e ORACLE_PASSWORD=OraclePass123 \
  -p 1521:1521 \
  gvenzl/oracle-free:latest
```

Then run the SQL script with an Oracle client or SQL Developer.

## Notes

The UI is designed around the spreadsheet example in the image: one payment note can include multiple invoices with different amounts.

The backend also includes an in-memory fallback so the project can run without a live Oracle instance while you are developing locally.
