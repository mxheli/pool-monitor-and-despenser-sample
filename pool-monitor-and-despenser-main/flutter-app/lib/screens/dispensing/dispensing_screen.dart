import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/dispensing_service.dart';
import '../../models/dispensing_job.dart';
import '../../widgets/app_logo.dart';

class DispensingScreen extends StatefulWidget {
  const DispensingScreen({Key? key}) : super(key: key);

  @override
  State<DispensingScreen> createState() => _DispensingScreenState();
}

class _DispensingScreenState extends State<DispensingScreen> {
  final DispensingService _service = DispensingService();

  static const String _deviceId = 'POOL-MONITOR-001';
  static const String _baseUrl  = 'http://localhost:5000/api';

  List<DispensingJob> _jobs = [];
  bool _isLoading           = true;
  bool _isStopped           = false;
  String? _error;

  double _hcl  = 0;
  double _soda = 0;
  double _cl   = 0;
  double _al   = 0;

  Map<String, String> _dispenserValues = {
    'dispenser1': '0', 'dispenser2': '0',
    'dispenser3': '0', 'dispenser4': '0',
  };

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadJobs(), _loadDispenserValues()]);
  }

  Future<void> _loadDispenserValues() async {
    try {
      final res = await http.get(Uri.parse('$_baseUrl/dispenser/get'));
      if (res.statusCode == 200 && mounted) {
        setState(() => _dispenserValues =
            Map<String, String>.from(json.decode(res.body)));
      }
    } catch (_) {}
  }

  Future<void> _loadJobs() async {
    setState(() { _isLoading = true; _error = null; });
    try {
      List<DispensingJob> jobs = [];
      try {
        final auto   = await _service.getJobsByDevice(_deviceId, limit: 50, status: 'auto');
        final manual = await _service.getJobsByDevice(_deviceId, limit: 50, status: 'manual');
        jobs = [...auto, ...manual];
        jobs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      } catch (_) {
        jobs = await _service.getAllJobs(deviceId: _deviceId);
      }
      if (!mounted) return;
      setState(() { _jobs = jobs; _isLoading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = e.toString(); _isLoading = false; });
    }
  }

  Future<void> _emergencyStop() async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          Icon(Icons.warning_rounded, color: Colors.red.shade700, size: 28),
          const SizedBox(width: 10),
          const Text('Emergency Stop'),
        ]),
        content: const Text(
          'This will immediately stop ALL chemical dispensing and reset all dispenser values to zero.\n\nAre you sure?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('STOP ALL'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await http.post(Uri.parse('$_baseUrl/dispenser/reset'));
      if (!mounted) return;
      setState(() {
        _isStopped = true;
        _dispenserValues = {'dispenser1':'0','dispenser2':'0','dispenser3':'0','dispenser4':'0'};
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('🛑 Emergency stop — all dispensing halted'),
        backgroundColor: Colors.red, duration: Duration(seconds: 4),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
    }
  }

  Future<void> _confirmDispense() async {
    if (_hcl == 0 && _soda == 0 && _cl == 0 && _al == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Set at least one chemical amount')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Manual Dispense'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('The following will be dispensed:'),
          const SizedBox(height: 12),
          if (_hcl  > 0) _confirmRow('HCl',      _hcl,  Colors.red.shade400),
          if (_soda > 0) _confirmRow('Soda',      _soda, Colors.blue.shade400),
          if (_cl   > 0) _confirmRow('Chlorine',  _cl,   Colors.green.shade600),
          if (_al   > 0) _confirmRow('Alum',      _al,   Colors.orange.shade700),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
            child: const Text('⚠️  Verify amounts before proceeding.',
                style: TextStyle(fontSize: 12, color: Colors.orange)),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1565C0), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Dispense'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await http.post(
        Uri.parse('$_baseUrl/dispenser/set'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'dispenser1': _hcl.toStringAsFixed(0),
          'dispenser2': _soda.toStringAsFixed(0),
          'dispenser3': _cl.toStringAsFixed(0),
          'dispenser4': _al.toStringAsFixed(0),
        }),
      );
      await _service.createDispensingJob(
        deviceId: _deviceId, hcl: _hcl, soda: _soda, cl: _cl, al: _al, flag: 'manual');
      if (!mounted) return;
      setState(() { _hcl = 0; _soda = 0; _cl = 0; _al = 0; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('✅ Manual dispense started!'), backgroundColor: Colors.green));
      _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
    }
  }

  Widget _confirmRow(String label, double val, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
      const Spacer(),
      Text('${val.toStringAsFixed(0)} ml', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
    ]),
  );

  Color _flagColor(String f) => f.toLowerCase() == 'auto' ? Colors.green.shade700 : Colors.orange.shade700;
  Color _flagBg(String f)    => f.toLowerCase() == 'auto' ? Colors.green.shade50  : Colors.orange.shade50;
  IconData _flagIcon(String f) => f.toLowerCase() == 'auto' ? Icons.smart_toy_outlined : Icons.pan_tool_outlined;

  String _formatDate(String ts) {
    try {
      final dt = DateTime.parse(ts).toLocal();
      final diff = DateTime.now().difference(dt);
      if (diff.inDays == 0) return 'Today ${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}';
      if (diff.inDays == 1) return 'Yesterday';
      return '${diff.inDays} days ago';
    } catch (_) { return ts; }
  }

  String _chemSummary(DispensingJob j) {
    final p = <String>[];
    if (j.hcl  > 0) p.add('HCl ${j.hcl.toStringAsFixed(0)}ml');
    if (j.soda > 0) p.add('Soda ${j.soda.toStringAsFixed(0)}ml');
    if (j.cl   > 0) p.add('Cl ${j.cl.toStringAsFixed(0)}ml');
    if (j.al   > 0) p.add('Alum ${j.al.toStringAsFixed(0)}ml');
    return p.isEmpty ? 'No chemicals' : p.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final role    = Provider.of<AuthProvider>(context, listen: false).currentUser?.role ?? 'viewer';
    final isAdmin = role == 'admin';

    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        title: const Text('Chemical Dispensing'),
        leading: const Padding(
          padding: EdgeInsets.all(8),
          child: AppLogo(size: 40, useWhiteBackground: true, backgroundColor: Color(0xFF1E88E5)),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadAll, tooltip: 'Refresh'),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            // ── Emergency Stop (admin only) ──────────────────────────────
            if (isAdmin) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  border: Border.all(color: Colors.red.shade200, width: 1.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  Icon(Icons.warning_rounded, color: Colors.red.shade700, size: 28),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Emergency Stop', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.red.shade900)),
                    const SizedBox(height: 2),
                    Text('Halt all chemical dispensing immediately', style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
                  ])),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _emergencyStop,
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                    child: const Text('STOP ALL', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
            ],

            // ── Status Banner ─────────────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF1565C0), Color(0xFF1976D2)]),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                const Icon(Icons.shield_outlined, color: Colors.white, size: 32),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_isStopped ? 'Dispensing stopped' : 'Auto dispensing active',
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('${_jobs.length} total jobs recorded',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ])),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: _isStopped ? Colors.grey : Colors.green,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(_isStopped ? 'OFF' : 'ON',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ]),
            ),
            const SizedBox(height: 16),

            // ── Dispenser Values ──────────────────────────────────────────
            const Text('CURRENT DISPENSER VALUES',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black54, letterSpacing: 0.5)),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10,
              childAspectRatio: 2.4, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              children: [
                _dispenserTile('HCl',      _dispenserValues['dispenser1'] ?? '0', Colors.red.shade400),
                _dispenserTile('Soda',     _dispenserValues['dispenser2'] ?? '0', Colors.blue.shade400),
                _dispenserTile('Chlorine', _dispenserValues['dispenser3'] ?? '0', Colors.green.shade600),
                _dispenserTile('Alum',     _dispenserValues['dispenser4'] ?? '0', Colors.orange.shade700),
              ],
            ),
            const SizedBox(height: 16),

            // ── Manual Dose (admin only) ──────────────────────────────────
            if (isAdmin) ...[
              const Text('MANUAL DOSE',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black54, letterSpacing: 0.5)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Set amounts and dispense', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 14),
                  _sliderRow('HCl',      _hcl,  Colors.red.shade400,    (v) => setState(() => _hcl  = v)),
                  _sliderRow('Soda',     _soda, Colors.blue.shade400,   (v) => setState(() => _soda = v)),
                  _sliderRow('Chlorine', _cl,   Colors.green.shade600,  (v) => setState(() => _cl   = v)),
                  _sliderRow('Alum',     _al,   Colors.orange.shade700, (v) => setState(() => _al   = v)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isStopped ? null : _confirmDispense,
                      icon: const Icon(Icons.water_drop),
                      label: const Text('Confirm & Dispense'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1565C0), foregroundColor: Colors.white,
                        disabledBackgroundColor: Colors.grey.shade300,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  if (_isStopped)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Center(child: Text('Dispensing is stopped. Restart server to reset.',
                          style: TextStyle(fontSize: 12, color: Colors.red))),
                    ),
                ]),
              ),
              const SizedBox(height: 16),
            ],

            // ── History ───────────────────────────────────────────────────
            const Text('DISPENSING HISTORY',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black54, letterSpacing: 0.5)),
            const SizedBox(height: 8),
            _isLoading
                ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                : _error != null
                    ? _errorWidget()
                    : _jobs.isEmpty
                        ? _emptyWidget()
                        : Container(
                            decoration: BoxDecoration(
                              color: Colors.white, borderRadius: BorderRadius.circular(12),
                              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))],
                            ),
                            child: Column(
                              children: List.generate(_jobs.length, (i) {
                                final job = _jobs[i];
                                return Column(children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                    child: Row(children: [
                                      Container(
                                        width: 36, height: 36,
                                        decoration: BoxDecoration(color: _flagBg(job.flag), shape: BoxShape.circle),
                                        child: Icon(_flagIcon(job.flag), color: _flagColor(job.flag), size: 18),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(_chemSummary(job), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                                        const SizedBox(height: 2),
                                        Text(_deviceId, style: TextStyle(fontSize: 11, color: Colors.grey[500])),
                                      ])),
                                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(color: _flagBg(job.flag), borderRadius: BorderRadius.circular(20)),
                                          child: Text(job.flag.toLowerCase(), style: TextStyle(fontSize: 11, color: _flagColor(job.flag), fontWeight: FontWeight.w600)),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(_formatDate(job.timestamp), style: TextStyle(fontSize: 11, color: Colors.grey[500])),
                                      ]),
                                    ]),
                                  ),
                                  if (i < _jobs.length - 1) const Divider(height: 1, indent: 60),
                                ]);
                              }),
                            ),
                          ),
            const SizedBox(height: 24),
          ]),
        ),
      ),
    );
  }

  Widget _dispenserTile(String label, String value, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white, borderRadius: BorderRadius.circular(10),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))],
    ),
    child: Row(children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        Text('$value ml', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      ]),
    ]),
  );

  Widget _sliderRow(String label, double value, Color color, ValueChanged<double> onChanged) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      SizedBox(width: 72, child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
      ])),
      Expanded(child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          activeTrackColor: color, thumbColor: color,
          inactiveTrackColor: color.withValues(alpha: 0.2), trackHeight: 4,
        ),
        child: Slider(value: value, min: 0, max: 100, divisions: 20, onChanged: onChanged),
      )),
      SizedBox(width: 48, child: Text('${value.toStringAsFixed(0)} ml',
          textAlign: TextAlign.right,
          style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600))),
    ]),
  );

  Widget _errorWidget() => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
    child: Column(children: [
      const Icon(Icons.wifi_off, size: 40, color: Colors.grey),
      const SizedBox(height: 12),
      const Text('Could not load dispensing history', style: TextStyle(color: Colors.grey)),
      const SizedBox(height: 12),
      ElevatedButton(onPressed: _loadAll, child: const Text('Retry')),
    ]),
  );

  Widget _emptyWidget() => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
    child: const Center(child: Text('No dispensing jobs yet.', style: TextStyle(color: Colors.grey))),
  );
}
