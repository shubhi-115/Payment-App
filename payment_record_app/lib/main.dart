import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

void main() {
  runApp(const PaymentRecordApp());
}

class PaymentRecordApp extends StatelessWidget {
  const PaymentRecordApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Payment Record Manager',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFB71C1C)),
        scaffoldBackgroundColor: const Color(0xFFF7F2F0),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFB71C1C),
          foregroundColor: Colors.white,
        ),
      ),
      home: const PaymentFormPage(),
    );
  }
}

class PaymentFormPage extends StatefulWidget {
  const PaymentFormPage({super.key});

  @override
  State<PaymentFormPage> createState() => _PaymentFormPageState();
}

class _PaymentFormPageState extends State<PaymentFormPage> {
  final _formKey = GlobalKey<FormState>();
  final noteNumberController = TextEditingController();
  final detailsController = TextEditingController();
  final amountFormatter = NumberFormat('#,##0.00');
  DateTime selectedDate = DateTime.now();
  String selectedType = 'Capital Expenditure';
  String enteredBy = '';
  String modifiedBy = '';
  String searchTerm = '';
  String invoiceSearchTerm = '';
  int selectedTab = 0;
  bool isSaving = false;
  bool isUploading = false;
  bool singleEntryMode = true;
  bool isEditing = false;
  int? editingNoteId;
  List<InvoiceEntry> invoices = [InvoiceEntry()];
  List<PaymentNote> notes = [];
  String invoiceAttachmentName = '';
  final Map<int, String> noteDocumentNames = {};
  final Map<int, String> noteDocumentUrls = {};
  final Map<String, String> invoiceDocumentNames = {};
  final Map<String, String> invoiceDocumentUrls = {};
  String newInvoiceNo = '';
  String newPoNo = '';
  String newInvoiceAmount = '';

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    try {
      final response = await http.get(Uri.parse('http://localhost:5000/api/paymentnotes'));
      if (!mounted) return;
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as List<dynamic>;
        setState(() {
          notes = body.map((item) => PaymentNote.fromJson(item)).toList();
        });
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backend is not running yet. Start the .NET API on localhost:5000.')),
      );
    }
  }

  void _resetForm() {
    setState(() {
      isEditing = false;
      editingNoteId = null;
      invoices = [InvoiceEntry()];
      noteNumberController.clear();
      detailsController.clear();
      selectedDate = DateTime.now();
      selectedType = 'Capital Expenditure';
      enteredBy = '';
      modifiedBy = '';
    });
  }

  void _openEditForm(PaymentNote note) {
    setState(() {
      isEditing = true;
      editingNoteId = note.id;
      selectedTab = 0;
      noteNumberController.text = note.paymentNoteNo;
      detailsController.text = note.details;
      selectedDate = note.dateOfSubmitting;
      selectedType = note.noteType;
      enteredBy = note.enteredBy;
      modifiedBy = note.modifiedBy ?? '';
      invoices = note.invoices
          .map((invoice) => InvoiceEntry()
            ..poNo = invoice.poNo
            ..invoiceNo = invoice.invoiceNo
            ..amount = invoice.amount)
          .toList();
      if (invoices.isEmpty) {
        invoices = [InvoiceEntry()];
      }
    });
  }

  Future<void> _saveNote() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final body = {
      'dateOfSubmitting': selectedDate.toIso8601String(),
      'paymentNoteNo': noteNumberController.text.trim(),
      'noteType': selectedType,
      'details': detailsController.text.trim(),
      'enteredBy': enteredBy.trim(),
      'createdDate': DateTime.now().toIso8601String(),
      if (isEditing || modifiedBy.trim().isNotEmpty) 'modifiedDate': DateTime.now().toIso8601String(),
      if (isEditing || modifiedBy.trim().isNotEmpty) 'modifiedBy': modifiedBy.trim().isNotEmpty ? modifiedBy.trim() : 'System',
      'invoices': invoices
          .where((invoice) => invoice.invoiceNo.trim().isNotEmpty || invoice.poNo.trim().isNotEmpty)
          .map((invoice) => {
              'poNo': invoice.poNo.trim(),
              'invoiceNo': invoice.invoiceNo.trim(),
              'amount': invoice.amount,
            })
          .toList(),
    };

    setState(() => isSaving = true);

    try {
      final uri = editingNoteId != null
          ? Uri.parse('http://localhost:5000/api/paymentnotes/${editingNoteId!}')
          : Uri.parse('http://localhost:5000/api/paymentnotes');

      final response = editingNoteId != null
          ? await http.put(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          : await http.post(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(body));

      if (!mounted) return;
      if (response.statusCode == 201 || response.statusCode == 200) {
        final saved = PaymentNote.fromJson(jsonDecode(response.body));
        setState(() {
          if (editingNoteId != null) {
            final index = notes.indexWhere((note) => note.id == editingNoteId);
            if (index != -1) {
              notes[index] = saved;
            }
          } else {
            notes.insert(0, saved);
          }
          _resetForm();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isEditing ? 'Payment note updated successfully.' : 'Payment note saved successfully.')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save failed: ${response.body}')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Connection error: $error')),
      );
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  Future<void> _uploadExcel() async {
    final uploadInput = html.FileUploadInputElement();
    uploadInput.accept = '.xlsx,.xls';
    uploadInput.click();

    await uploadInput.onChange.first;
    final file = uploadInput.files?.first;
    if (file == null) {
      return;
    }

    setState(() => isUploading = true);

    try {
      final reader = html.FileReader();
      reader.readAsArrayBuffer(file);
      await reader.onLoad.first;

      final result = reader.result;
      if (result is! ByteBuffer) {
        throw Exception('Unable to read Excel file content.');
      }

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('http://localhost:5000/api/paymentnotes/import'),
      );

      request.files.add(
        http.MultipartFile.fromBytes('file', result.asUint8List(), filename: file.name),
      );

      final streamedResponse = await request.send();
      final responseBody = await streamedResponse.stream.bytesToString();

      if (!mounted) return;

      if (streamedResponse.statusCode == 200 || streamedResponse.statusCode == 201) {
        final imported = (jsonDecode(responseBody) as List<dynamic>)
            .map((item) => PaymentNote.fromJson(item))
            .toList();
        setState(() {
          notes = [...imported, ...notes];
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${imported.length} note(s) from Excel.')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Excel import failed: $responseBody')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Upload error: $error')),
      );
    } finally {
      if (mounted) setState(() => isUploading = false);
    }
  }

  Future<void> _uploadInvoiceAttachment() async {
    final uploadInput = html.FileUploadInputElement();
    uploadInput.accept = '.pdf,.jpg,.jpeg,.png';
    uploadInput.click();

    await uploadInput.onChange.first;
    final file = uploadInput.files?.first;
    if (file == null) {
      return;
    }

    final blobUrl = html.Url.createObjectUrlFromBlob(file);
    final key = selectedTab == 2 && notes.isNotEmpty ? 'selected-invoice' : 'invoice';

    setState(() {
      invoiceAttachmentName = file.name;
      invoiceDocumentNames[key] = file.name;
      invoiceDocumentUrls[key] = blobUrl;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Invoice attachment selected: ${file.name}')),
    );
  }

  Future<void> _uploadNoteDocument() async {
    final uploadInput = html.FileUploadInputElement();
    uploadInput.accept = '.pdf,.jpg,.jpeg,.png';
    uploadInput.click();

    await uploadInput.onChange.first;
    final file = uploadInput.files?.first;
    if (file == null) {
      return;
    }

    final selectedNoteId = notes.isNotEmpty ? notes.first.id : 0;
    final blobUrl = html.Url.createObjectUrlFromBlob(file);

    setState(() {
      noteDocumentNames[selectedNoteId] = file.name;
      noteDocumentUrls[selectedNoteId] = blobUrl;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Note document uploaded: ${file.name}')),
    );
  }

  void _previewDocument(String? url, String? label) {
    if (url == null || url.isEmpty || label == null || label.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No document available to preview.')),
      );
      return;
    }

    html.window.open(url, '_blank');
  }

  void _addInvoiceToNote() {
    if (invoiceSearchTerm.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Search a note number first.')),
      );
      return;
    }

    final noteIndex = notes.indexWhere((note) => note.paymentNoteNo.toLowerCase().contains(invoiceSearchTerm.trim().toLowerCase()));
    if (noteIndex == -1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Note not found.')),
      );
      return;
    }

    final invoiceNo = newInvoiceNo.trim();
    final poNo = newPoNo.trim();
    final amount = double.tryParse(newInvoiceAmount.trim()) ?? 0;

    if (invoiceNo.isEmpty || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invoice number and amount are required.')),
      );
      return;
    }

    setState(() {
      notes[noteIndex] = PaymentNote(
        id: notes[noteIndex].id,
        dateOfSubmitting: notes[noteIndex].dateOfSubmitting,
        paymentNoteNo: notes[noteIndex].paymentNoteNo,
        noteType: notes[noteIndex].noteType,
        details: notes[noteIndex].details,
        enteredBy: notes[noteIndex].enteredBy,
        createdDate: notes[noteIndex].createdDate,
        modifiedDate: DateTime.now(),
        modifiedBy: enteredBy.trim().isNotEmpty ? enteredBy.trim() : 'System',
        invoices: [
          ...notes[noteIndex].invoices,
          Invoice(poNo: poNo, invoiceNo: invoiceNo, amount: amount),
        ],
      );
      invoiceSearchTerm = '';
      newInvoiceNo = '';
      newPoNo = '';
      newInvoiceAmount = '';
      invoiceAttachmentName = '';
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('New invoice added to selected note.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('PNB Payment Record'),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 900;
          final filteredNotes = notes.where((note) {
            final search = searchTerm.trim().toLowerCase();
            if (search.isEmpty) return true;
            return note.paymentNoteNo.toLowerCase().contains(search) ||
                note.noteType.toLowerCase().contains(search) ||
                note.details.toLowerCase().contains(search) ||
                note.invoices.any((invoice) => invoice.invoiceNo.toLowerCase().contains(search));
          }).toList();

          final selectedNote = filteredNotes.isNotEmpty ? filteredNotes.first : null;
          final selectedInvoice = selectedNote != null && selectedNote.invoices.isNotEmpty
              ? selectedNote.invoices.first
              : null;

          final pageContent = selectedTab == 0
              ? _buildEntryPage(isWide)
              : _buildListPage(filteredNotes, isWide);

          return Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFFB71C1C),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Go Green. Save Earth.',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        _navButton('Note Entry', 0),
                        const SizedBox(width: 8),
                        _navButton('Upload & Review', 1),
                        const SizedBox(width: 8),
                        _navButton('All Records', 2),
                      ],
                    )
                  ],
                ),
              ),
              Expanded(child: pageContent),
            ],
          );
        },
      ),
    );
  }

  Widget _navButton(String label, int index) {
    final selected = selectedTab == index;
    return ElevatedButton(
      onPressed: () => setState(() => selectedTab = index),
      style: ElevatedButton.styleFrom(
        backgroundColor: selected ? Colors.white : const Color(0xFF8B1717),
        foregroundColor: selected ? const Color(0xFFB71C1C) : Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildEntryPage(bool isWide) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: isWide ? 500 : double.infinity,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFB71C1C), Color(0xFF2E7D32)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Go Green. Save Earth.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Sustainable banking made simple',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Payment Note Details',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFFB71C1C)),
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Enter row')),
                      ButtonSegment(value: false, label: Text('Bulk upload')),
                    ],
                    selected: {singleEntryMode},
                    onSelectionChanged: (value) => setState(() => singleEntryMode = value.first),
                  ),
                  const SizedBox(height: 20),
                  if (singleEntryMode) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: noteNumberController,
                            decoration: const InputDecoration(labelText: 'Payment Note No'),
                            validator: (value) => value == null || value.trim().isEmpty ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final date = await showDatePicker(
                                context: context,
                                initialDate: selectedDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (date != null) {
                                setState(() => selectedDate = date);
                              }
                            },
                            child: InputDecorator(
                              decoration: const InputDecoration(labelText: 'Date of submitting'),
                              child: Text(DateFormat('dd MMM yyyy').format(selectedDate)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      value: selectedType,
                      items: const [
                        DropdownMenuItem(value: 'Capital Expenditure', child: Text('Capital Expenditure')),
                        DropdownMenuItem(value: 'Revenue Expenditure', child: Text('Revenue Expenditure')),
                      ],
                      onChanged: (value) => setState(() => selectedType = value ?? 'Capital Expenditure'),
                      decoration: const InputDecoration(labelText: 'Note Type'),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: detailsController,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Details'),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Invoices', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        TextButton.icon(
                          onPressed: () => setState(() => invoices.add(InvoiceEntry())),
                          icon: const Icon(Icons.add),
                          label: const Text('Add Invoice'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...List.generate(invoices.length, (index) {
                      final invoice = invoices[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    initialValue: invoice.poNo,
                                    onChanged: (value) => invoice.poNo = value,
                                    decoration: const InputDecoration(labelText: 'PO No'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    initialValue: invoice.invoiceNo,
                                    onChanged: (value) => invoice.invoiceNo = value,
                                    decoration: const InputDecoration(labelText: 'Invoice No'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    initialValue: invoice.amount == 0 ? '' : invoice.amount.toString(),
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (value) {
                                      final parsed = double.tryParse(value) ?? 0;
                                      invoice.amount = parsed;
                                    },
                                    decoration: const InputDecoration(labelText: 'Amount'),
                                  ),
                                ),
                                if (invoices.length > 1)
                                  IconButton(
                                    onPressed: () => setState(() => invoices.removeAt(index)),
                                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 20),
                    TextFormField(
                      initialValue: enteredBy,
                      onChanged: (value) => enteredBy = value,
                      decoration: const InputDecoration(labelText: 'Entered By'),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      initialValue: modifiedBy,
                      onChanged: (value) => modifiedBy = value,
                      decoration: const InputDecoration(
                        labelText: 'Modified By',
                        hintText: 'Only fill when the row is edited',
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (isEditing)
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: _resetForm,
                            icon: const Icon(Icons.cancel),
                            label: const Text('Cancel edit'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: isSaving ? null : _saveNote,
                        icon: isSaving
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.save),
                        label: Text(isSaving ? 'Saving...' : isEditing ? 'Update Payment Note' : 'Save Payment Note'),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Upload an Excel file with headers like Payment Note No, Date of Submitting, Note Type, Details, PO No, Invoice No, Amount, Entered By, Modified By.',
                      style: TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: isUploading ? null : _uploadExcel,
                        icon: isUploading
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.upload_file),
                        label: Text(isUploading ? 'Uploading...' : 'Upload Excel Sheet'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (isWide)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Preview / Saved Records',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          headingRowColor: WidgetStateProperty.all(Colors.blue.shade50),
                          columns: const [
                            DataColumn(label: Text('Date')),
                            DataColumn(label: Text('Note No')),
                            DataColumn(label: Text('Type')),
                            DataColumn(label: Text('Details')),
                            DataColumn(label: Text('PO No')),
                            DataColumn(label: Text('Invoice No')),
                            DataColumn(label: Text('Amount')),
                          ],
                          rows: notes.expand((note) {
                            if (note.invoices.isEmpty) {
                              return [
                                DataRow(cells: [
                                  DataCell(Text(DateFormat('dd/MM/yyyy').format(note.dateOfSubmitting))),
                                  DataCell(Text(note.paymentNoteNo)),
                                  DataCell(Text(note.noteType)),
                                  DataCell(Text(note.details)),
                                  DataCell(const Text('-')),
                                  DataCell(const Text('-')),
                                  DataCell(const Text('-')),
                                ])
                              ];
                            }
                            return note.invoices.map((invoice) => DataRow(cells: [
                              DataCell(Text(DateFormat('dd/MM/yyyy').format(note.dateOfSubmitting))),
                              DataCell(Text(note.paymentNoteNo)),
                              DataCell(Text(note.noteType)),
                              DataCell(Text(note.details)),
                              DataCell(Text(invoice.poNo)),
                              DataCell(Text(invoice.invoiceNo)),
                              DataCell(Text('₹${amountFormatter.format(invoice.amount)}')),
                            ]));
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildListPage(List<PaymentNote> filteredNotes, bool isWide) {
    final selectedNote = filteredNotes.isNotEmpty ? filteredNotes.first : null;
    final invoiceList = selectedNote?.invoices ?? const <Invoice>[];
    String? selectedInvoiceNo = invoiceList.isNotEmpty ? invoiceList.first.invoiceNo : null;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Search and review notes', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(labelText: 'Search by note no, invoice no, or details'),
                        onChanged: (value) => setState(() => searchTerm = value),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: isUploading ? null : _uploadExcel,
                      icon: isUploading
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.upload_file),
                      label: Text(isUploading ? 'Uploading...' : 'Upload Excel'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.vertical,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Date')),
                          DataColumn(label: Text('Note No')),
                          DataColumn(label: Text('Type')),
                          DataColumn(label: Text('Details')),
                          DataColumn(label: Text('Invoice No')),
                          DataColumn(label: Text('Amount')),
                        ],
                        rows: filteredNotes.expand((note) {
                          if (note.invoices.isEmpty) {
                            return [
                              DataRow(cells: [
                                DataCell(Text(DateFormat('dd/MM/yyyy').format(note.dateOfSubmitting))),
                                DataCell(Text(note.paymentNoteNo)),
                                DataCell(Text(note.noteType)),
                                DataCell(Text(note.details)),
                                DataCell(const Text('-')),
                                DataCell(const Text('-')),
                              ])
                            ];
                          }
                          return note.invoices.map((invoice) => DataRow(cells: [
                            DataCell(Text(DateFormat('dd/MM/yyyy').format(note.dateOfSubmitting))),
                            DataCell(Text(note.paymentNoteNo)),
                            DataCell(Text(note.noteType)),
                            DataCell(Text(note.details)),
                            DataCell(Text(invoice.invoiceNo)),
                            DataCell(Text('₹${amountFormatter.format(invoice.amount)}')),
                          ]));
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (isWide) ...[
            const SizedBox(width: 20),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: selectedNote == null
                    ? const Center(child: Text('No note selected'))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Note details and invoice viewer', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            value: selectedInvoiceNo,
                            decoration: const InputDecoration(labelText: 'Select invoice'),
                            items: invoiceList
                                .map((invoice) => DropdownMenuItem(
                                      value: invoice.invoiceNo,
                                      child: Text(invoice.invoiceNo),
                                    ))
                                .toList(),
                            onChanged: (value) => setState(() => selectedInvoiceNo = value),
                          ),
                          const SizedBox(height: 20),
                          if (selectedInvoiceNo != null)
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF9F2F2),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Note No: ${selectedNote.paymentNoteNo}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 8),
                                  Text('Invoice No: $selectedInvoiceNo'),
                                  const SizedBox(height: 8),
                                  Text('Amount: ₹${amountFormatter.format(invoiceList.firstWhere((invoice) => invoice.invoiceNo == selectedInvoiceNo).amount)}'),
                                  const SizedBox(height: 8),
                                  Text('PO No: ${invoiceList.firstWhere((invoice) => invoice.invoiceNo == selectedInvoiceNo).poNo}'),
                                ],
                              ),
                            ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _uploadInvoiceAttachment,
                                  icon: const Icon(Icons.upload_file),
                                  label: Text(invoiceAttachmentName.isEmpty ? 'Upload invoice bill' : invoiceAttachmentName),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _previewDocument(
                                    invoiceDocumentUrls['${selectedNote.id}-$selectedInvoiceNo'],
                                    invoiceDocumentNames['${selectedNote.id}-$selectedInvoiceNo'],
                                  ),
                                  icon: const Icon(Icons.visibility),
                                  label: const Text('Preview bill'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _uploadNoteDocument,
                                  icon: const Icon(Icons.upload_file),
                                  label: Text(noteDocumentNames[selectedNote.id] ?? 'Upload note document'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _previewDocument(
                                    noteDocumentUrls[selectedNote.id],
                                    noteDocumentNames[selectedNote.id],
                                  ),
                                  icon: const Icon(Icons.remove_red_eye),
                                  label: const Text('Preview note'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () => _openEditForm(selectedNote),
                                  icon: const Icon(Icons.edit),
                                  label: const Text('Edit note'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () {
                                    setState(() => selectedTab = 0);
                                    _openEditForm(selectedNote);
                                  },
                                  icon: const Icon(Icons.add_circle_outline),
                                  label: const Text('Add invoice'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          const Text('Optional: upload PDF or image if the vendor provides the bill or note copy.'),
                        ],
                      ),
              ),
            )
          ]
        ],
      ),
    );
  }

  Widget _buildRecordsTablePage(List<PaymentNote> filteredNotes, bool isWide) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('All note rows', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Date')),
                    DataColumn(label: Text('Note No')),
                    DataColumn(label: Text('Type')),
                    DataColumn(label: Text('Details')),
                    DataColumn(label: Text('Invoice No')),
                    DataColumn(label: Text('Amount')),
                    DataColumn(label: Text('Action')),
                  ],
                  rows: filteredNotes.expand((note) {
                    if (note.invoices.isEmpty) {
                      return [
                        DataRow(cells: [
                          DataCell(Text(DateFormat('dd/MM/yyyy').format(note.dateOfSubmitting))),
                          DataCell(Text(note.paymentNoteNo)),
                          DataCell(Text(note.noteType)),
                          DataCell(Text(note.details)),
                          DataCell(const Text('-')),
                          DataCell(const Text('-')),
                          DataCell(
                            TextButton.icon(
                              onPressed: () => _openEditForm(note),
                              icon: const Icon(Icons.edit),
                              label: const Text('Edit'),
                            ),
                          ),
                        ])
                      ];
                    }

                    return note.invoices.map((invoice) => DataRow(cells: [
                      DataCell(Text(DateFormat('dd/MM/yyyy').format(note.dateOfSubmitting))),
                      DataCell(Text(note.paymentNoteNo)),
                      DataCell(Text(note.noteType)),
                      DataCell(Text(note.details)),
                      DataCell(Text(invoice.invoiceNo)),
                      DataCell(Text('₹${amountFormatter.format(invoice.amount)}')),
                      DataCell(
                        TextButton.icon(
                          onPressed: () => _openEditForm(note),
                          icon: const Icon(Icons.edit),
                          label: const Text('Edit'),
                        ),
                      ),
                    ]));
                  }).toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class InvoiceEntry {
  String poNo = '';
  String invoiceNo = '';
  double amount = 0.0;
}

class PaymentNote {
  final int id;
  final DateTime dateOfSubmitting;
  final String paymentNoteNo;
  final String noteType;
  final String details;
  final String enteredBy;
  final DateTime createdDate;
  final DateTime? modifiedDate;
  final String? modifiedBy;
  final List<Invoice> invoices;

  PaymentNote({
    required this.id,
    required this.dateOfSubmitting,
    required this.paymentNoteNo,
    required this.noteType,
    required this.details,
    required this.enteredBy,
    required this.createdDate,
    this.modifiedDate,
    this.modifiedBy,
    required this.invoices,
  });

  factory PaymentNote.fromJson(Map<String, dynamic> json) {
    return PaymentNote(
      id: json['id'] ?? 0,
      dateOfSubmitting: DateTime.parse(json['dateOfSubmitting'] ?? DateTime.now().toIso8601String()),
      paymentNoteNo: json['paymentNoteNo'] ?? '',
      noteType: json['noteType'] ?? 'Capital Expenditure',
      details: json['details'] ?? '',
      enteredBy: json['enteredBy'] ?? '',
      createdDate: DateTime.tryParse(json['createdDate'] ?? '') ?? DateTime.now(),
      modifiedDate: json['modifiedDate'] == null ? null : DateTime.tryParse(json['modifiedDate'] ?? ''),
      modifiedBy: json['modifiedBy'],
      invoices: ((json['invoices'] ?? []) as List<dynamic>)
          .map((invoice) => Invoice.fromJson(invoice))
          .toList(),
    );
  }
}

class Invoice {
  final String poNo;
  final String invoiceNo;
  final double amount;

  Invoice({required this.poNo, required this.invoiceNo, required this.amount});

  factory Invoice.fromJson(Map<String, dynamic> json) {
    return Invoice(
      poNo: json['poNo'] ?? '',
      invoiceNo: json['invoiceNo'] ?? '',
      amount: (json['amount'] ?? 0).toDouble(),
    );
  }
}
