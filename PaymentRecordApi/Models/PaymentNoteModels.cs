namespace PaymentRecordApi.Models;

public class InvoiceItem
{
    public string PoNo { get; set; } = string.Empty;
    public string InvoiceNo { get; set; } = string.Empty;
    public decimal Amount { get; set; }
}

public class PaymentNoteRequest
{
    public DateTime DateOfSubmitting { get; set; } = DateTime.Today;
    public string PaymentNoteNo { get; set; } = string.Empty;
    public string NoteType { get; set; } = "Capital Expenditure";
    public string Details { get; set; } = string.Empty;
    public string EnteredBy { get; set; } = string.Empty;
    public DateTime CreatedDate { get; set; } = DateTime.Today;
    public DateTime? ModifiedDate { get; set; }
    public string? ModifiedBy { get; set; }
    public List<InvoiceItem> Invoices { get; set; } = new();
}

public class PaymentNoteRecord : PaymentNoteRequest
{
    public int Id { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}
