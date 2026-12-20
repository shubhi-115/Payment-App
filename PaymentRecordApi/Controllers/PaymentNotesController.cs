using Microsoft.AspNetCore.Mvc;
using PaymentRecordApi.Models;
using PaymentRecordApi.Services;

namespace PaymentRecordApi.Controllers;

[ApiController]
[Route("api/[controller]")]
public class PaymentNotesController : ControllerBase
{
    private readonly PaymentNoteRepository _repository;

    public PaymentNotesController(PaymentNoteRepository repository)
    {
        _repository = repository;
    }

    [HttpGet]
    public async Task<ActionResult<IEnumerable<PaymentNoteRecord>>> GetAll()
    {
        var notes = await _repository.GetAllAsync();
        return Ok(notes);
    }

    [HttpPost]
    public async Task<ActionResult<PaymentNoteRecord>> Create([FromBody] PaymentNoteRequest request)
    {
        if (string.IsNullOrWhiteSpace(request.PaymentNoteNo))
        {
            return BadRequest("Payment note number is required.");
        }

        if (request.Invoices == null || request.Invoices.Count == 0)
        {
            return BadRequest("At least one invoice is required.");
        }

        var created = await _repository.CreateAsync(request);
        return CreatedAtAction(nameof(GetAll), new { id = created.Id }, created);
    }

    [HttpPost("import")]
    public async Task<ActionResult<List<PaymentNoteRecord>>> Import([FromForm] IFormFile file)
    {
        if (file == null || file.Length == 0)
        {
            return BadRequest("Excel file is required.");
        }

        if (!file.FileName.EndsWith(".xlsx", StringComparison.OrdinalIgnoreCase) &&
            !file.FileName.EndsWith(".xls", StringComparison.OrdinalIgnoreCase))
        {
            return BadRequest("Only Excel files (.xlsx, .xls) are supported.");
        }

        await using var stream = file.OpenReadStream();
        var importedNotes = await _repository.ImportFromExcelAsync(stream);
        return Ok(importedNotes);
    }
}
