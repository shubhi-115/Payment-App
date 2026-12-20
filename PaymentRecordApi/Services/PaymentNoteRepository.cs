using ClosedXML.Excel;
using Oracle.ManagedDataAccess.Client;
using PaymentRecordApi.Models;

namespace PaymentRecordApi.Services;

public class PaymentNoteRepository
{
    private readonly ILogger<PaymentNoteRepository> _logger;
    private readonly IConfiguration _configuration;
    private readonly List<PaymentNoteRecord> _inMemoryNotes = new();
    private readonly bool _useOracleDb;

    public PaymentNoteRepository(IConfiguration configuration, ILogger<PaymentNoteRepository> logger)
    {
        _configuration = configuration;
        _logger = logger;
        _useOracleDb = configuration.GetValue<bool>("UseOracleDb");
    }

    public async Task<List<PaymentNoteRecord>> GetAllAsync()
    {
        if (_useOracleDb)
        {
            try
            {
                return await GetAllFromOracleAsync();
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Oracle database fetch failed. Falling back to in-memory data.");
            }
        }

        return _inMemoryNotes
            .OrderByDescending(n => n.DateOfSubmitting)
            .ThenByDescending(n => n.Id)
            .ToList();
    }

    public async Task<PaymentNoteRecord> CreateAsync(PaymentNoteRequest request)
    {
        if (_useOracleDb)
        {
            try
            {
                return await CreateInOracleAsync(request);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Oracle database insert failed. Falling back to in-memory data.");
            }
        }

        var note = new PaymentNoteRecord
        {
            Id = _inMemoryNotes.Count == 0 ? 1 : _inMemoryNotes.Max(x => x.Id) + 1,
            DateOfSubmitting = request.DateOfSubmitting,
            PaymentNoteNo = request.PaymentNoteNo,
            NoteType = request.NoteType,
            Details = request.Details,
            EnteredBy = request.EnteredBy,
            CreatedDate = request.CreatedDate == default ? DateTime.Today : request.CreatedDate,
            ModifiedDate = request.ModifiedDate,
            ModifiedBy = string.IsNullOrWhiteSpace(request.ModifiedBy) ? null : request.ModifiedBy,
            Invoices = request.Invoices ?? new List<InvoiceItem>(),
            CreatedAt = DateTime.UtcNow
        };

        _inMemoryNotes.Add(note);
        return note;
    }

    public async Task<List<PaymentNoteRecord>> ImportFromExcelAsync(Stream fileStream)
    {
        using var workbook = new XLWorkbook(fileStream);
        var sheet = workbook.Worksheets.FirstOrDefault() ?? throw new InvalidOperationException("Excel file does not contain a worksheet.");

        var rows = new List<PaymentNoteRequest>();
        var headers = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

        foreach (var cell in sheet.Row(1).Cells())
        {
            var value = cell.IsEmpty() ? string.Empty : cell.GetString().Trim();
            if (!string.IsNullOrWhiteSpace(value))
            {
                headers[value] = cell.Address.ColumnNumber - 1;
            }
        }

        var rowCount = sheet.RowsUsed().Count();
        for (var rowIndex = 2; rowIndex <= rowCount; rowIndex++)
        {
            var row = sheet.Row(rowIndex);
            if (row.Cells().All(c => string.IsNullOrWhiteSpace(c.GetString())))
            {
                continue;
            }

            var noteNo = GetCellValue(row, headers, new[] { "payment note no", "payment_note_no", "note number", "note_no", "payment note" });
            if (string.IsNullOrWhiteSpace(noteNo))
            {
                continue;
            }

            var dateText = GetCellValue(row, headers, new[] { "date of submitting", "date", "submitted date", "payment date" });
            var noteType = GetCellValue(row, headers, new[] { "note type", "type", "payment type" });
            var details = GetCellValue(row, headers, new[] { "details", "description", "remarks" });
            var enteredBy = GetCellValue(row, headers, new[] { "entered by", "entered_by", "enteredby", "created by", "submitted by" });
            var modifiedBy = GetCellValue(row, headers, new[] { "modified by", "modified_by", "updated by", "last modified by" });
            var createdDateText = GetCellValue(row, headers, new[] { "created date", "created_date", "crtdate", "crt date" });
            var modifiedDateText = GetCellValue(row, headers, new[] { "modified date", "modified_date", "updated date", "last modified date" });
            var poNo = GetCellValue(row, headers, new[] { "po no", "po_no", "po" });
            var invoiceNo = GetCellValue(row, headers, new[] { "invoice no", "invoice_no", "invoice" });
            var amountText = GetCellValue(row, headers, new[] { "amount", "invoice amount" });

            if (!DateTime.TryParse(dateText, out var parsedDate))
            {
                parsedDate = DateTime.Today;
            }

            var createdDate = DateTime.TryParse(createdDateText, out var createdParsedDate) ? createdParsedDate : DateTime.Today;
            var modifiedDate = DateTime.TryParse(modifiedDateText, out var modifiedParsedDate) ? modifiedParsedDate : DateTime.Today;

            if (string.IsNullOrWhiteSpace(noteType))
            {
                noteType = "Capital Expenditure";
            }

            if (!decimal.TryParse(amountText, out var amount))
            {
                amount = 0m;
            }

            var matching = rows.FirstOrDefault(x =>
                x.PaymentNoteNo.Equals(noteNo, StringComparison.OrdinalIgnoreCase) &&
                x.DateOfSubmitting.Date == parsedDate.Date &&
                x.NoteType.Equals(noteType, StringComparison.OrdinalIgnoreCase) &&
                x.Details.Equals(details, StringComparison.OrdinalIgnoreCase));

            if (matching == null)
            {
                matching = new PaymentNoteRequest
                {
                    PaymentNoteNo = noteNo,
                    DateOfSubmitting = parsedDate,
                    NoteType = noteType,
                    Details = details,
                    EnteredBy = enteredBy,
                    CreatedDate = createdDate,
                    ModifiedDate = string.IsNullOrWhiteSpace(modifiedBy) ? null : modifiedDate,
                    ModifiedBy = string.IsNullOrWhiteSpace(modifiedBy) ? null : modifiedBy,
                    Invoices = new List<InvoiceItem>()
                };
                rows.Add(matching);
            }

            matching.Invoices.Add(new InvoiceItem
            {
                PoNo = poNo,
                InvoiceNo = invoiceNo,
                Amount = amount
            });
        }

        var createdNotes = new List<PaymentNoteRecord>();
        foreach (var request in rows)
        {
            createdNotes.Add(await CreateAsync(request));
        }

        return createdNotes;
    }

    private static string GetCellValue(IXLRow row, Dictionary<string, int> headers, string[] aliases)
    {
        foreach (var alias in aliases)
        {
            if (headers.TryGetValue(alias, out var index))
            {
                var cell = row.Cell(index + 1);
                return cell.IsEmpty() ? string.Empty : cell.GetString().Trim();
            }
        }

        return string.Empty;
    }

    private async Task<List<PaymentNoteRecord>> GetAllFromOracleAsync()
    {
        var connectionString = _configuration.GetConnectionString("OracleDb");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            throw new InvalidOperationException("OracleDb connection string is missing.");
        }

        var notes = new Dictionary<int, PaymentNoteRecord>();

        await using var connection = new OracleConnection(connectionString);
        await connection.OpenAsync();

        await using var command = new OracleCommand(
            @"
            SELECT pn.id,
                   pn.date_of_submitting,
                   pn.payment_note_no,
                   pn.note_type,
                   pn.details,
                   pn.entered_by,
                   pn.created_date,
                   pn.modified_date,
                   pn.modified_by,
                   pn.created_at,
                   pni.po_no,
                   pni.invoice_no,
                   pni.amount
            FROM payment_note pn
            LEFT JOIN payment_note_invoice pni ON pni.payment_note_id = pn.id
            ORDER BY pn.date_of_submitting DESC, pn.id DESC, pni.id ASC",
            connection);

        await using var reader = await command.ExecuteReaderAsync();

        while (await reader.ReadAsync())
        {
            var noteId = reader.GetInt32(0);
            if (!notes.TryGetValue(noteId, out var note))
            {
                note = new PaymentNoteRecord
                {
                    Id = noteId,
                    DateOfSubmitting = reader.GetDateTime(1),
                    PaymentNoteNo = reader.GetString(2),
                    NoteType = reader.GetString(3),
                    Details = reader.IsDBNull(4) ? string.Empty : reader.GetString(4),
                    EnteredBy = reader.IsDBNull(5) ? string.Empty : reader.GetString(5),
                    CreatedDate = reader.IsDBNull(6) ? DateTime.Today : reader.GetDateTime(6),
                    ModifiedDate = reader.IsDBNull(7) ? null : reader.GetDateTime(7),
                    ModifiedBy = reader.IsDBNull(8) ? null : reader.GetString(8),
                    CreatedAt = reader.IsDBNull(9) ? DateTime.UtcNow : reader.GetDateTime(9),
                    Invoices = new List<InvoiceItem>()
                };
                notes[noteId] = note;
            }

            if (!reader.IsDBNull(10))
            {
                note.Invoices.Add(new InvoiceItem
                {
                    PoNo = reader.IsDBNull(10) ? string.Empty : reader.GetString(10),
                    InvoiceNo = reader.IsDBNull(11) ? string.Empty : reader.GetString(11),
                    Amount = reader.IsDBNull(12) ? 0m : reader.GetDecimal(12)
                });
            }
        }

        return notes.Values.ToList();
    }

    private async Task<PaymentNoteRecord> CreateInOracleAsync(PaymentNoteRequest request)
    {
        var connectionString = _configuration.GetConnectionString("OracleDb");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            throw new InvalidOperationException("OracleDb connection string is missing.");
        }

        await using var connection = new OracleConnection(connectionString);
        await connection.OpenAsync();

        await using (var noteCommand = new OracleCommand(
                 @"INSERT INTO payment_note (date_of_submitting, payment_note_no, note_type, details, entered_by, created_date, modified_date, modified_by)
                   VALUES (:p_date, :p_payment_note_no, :p_note_type, :p_details, :p_entered_by, :p_created_date, :p_modified_date, :p_modified_by)
                   RETURNING id INTO :p_id",
                 connection))
        {
            noteCommand.Parameters.Add(new OracleParameter("p_date", OracleDbType.Date, request.DateOfSubmitting.Date, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_payment_note_no", OracleDbType.Varchar2, request.PaymentNoteNo, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_note_type", OracleDbType.Varchar2, request.NoteType, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_details", OracleDbType.Varchar2, request.Details ?? string.Empty, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_entered_by", OracleDbType.Varchar2, string.IsNullOrWhiteSpace(request.EnteredBy) ? string.Empty : request.EnteredBy, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_created_date", OracleDbType.Date, (request.CreatedDate == default ? DateTime.Today : request.CreatedDate).Date, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_modified_date", OracleDbType.Date, request.ModifiedDate.HasValue ? request.ModifiedDate.Value.Date : DBNull.Value, System.Data.ParameterDirection.Input));
            noteCommand.Parameters.Add(new OracleParameter("p_modified_by", OracleDbType.Varchar2, string.IsNullOrWhiteSpace(request.ModifiedBy) ? DBNull.Value : request.ModifiedBy, System.Data.ParameterDirection.Input));
            var idParameter = new OracleParameter("p_id", OracleDbType.Decimal, System.Data.ParameterDirection.Output);
            noteCommand.Parameters.Add(idParameter);

            await noteCommand.ExecuteNonQueryAsync();

            var noteId = Convert.ToInt32(idParameter.Value);

            foreach (var invoice in request.Invoices)
            {
                await using var invoiceCommand = new OracleCommand(
                    @"INSERT INTO payment_note_invoice (payment_note_id, po_no, invoice_no, amount)
                      VALUES (:p_payment_note_id, :p_po_no, :p_invoice_no, :p_amount)",
                    connection);

                invoiceCommand.Parameters.Add(new OracleParameter("p_payment_note_id", OracleDbType.Decimal, noteId, System.Data.ParameterDirection.Input));
                invoiceCommand.Parameters.Add(new OracleParameter("p_po_no", OracleDbType.Varchar2, invoice.PoNo ?? string.Empty, System.Data.ParameterDirection.Input));
                invoiceCommand.Parameters.Add(new OracleParameter("p_invoice_no", OracleDbType.Varchar2, invoice.InvoiceNo, System.Data.ParameterDirection.Input));
                invoiceCommand.Parameters.Add(new OracleParameter("p_amount", OracleDbType.Decimal, invoice.Amount, System.Data.ParameterDirection.Input));

                await invoiceCommand.ExecuteNonQueryAsync();
            }

            return new PaymentNoteRecord
            {
                Id = noteId,
                DateOfSubmitting = request.DateOfSubmitting,
                PaymentNoteNo = request.PaymentNoteNo,
                NoteType = request.NoteType,
                Details = request.Details ?? string.Empty,
                EnteredBy = request.EnteredBy,
                CreatedDate = request.CreatedDate == default ? DateTime.Today : request.CreatedDate,
                ModifiedDate = request.ModifiedDate,
                ModifiedBy = string.IsNullOrWhiteSpace(request.ModifiedBy) ? null : request.ModifiedBy,
                Invoices = request.Invoices ?? new List<InvoiceItem>(),
                CreatedAt = DateTime.UtcNow
            };
        }
    }
}
