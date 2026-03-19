import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web3dart/web3dart.dart';

// ─── Data models ──────────────────────────────────────────────────────────────

/// Maps to the contract's VerifySummary struct returned by verify().
class VerifySummary {
  final bool isGenuine;
  final bool isExpired;
  final bool isRecalled;
  final String currentOwner;
  final String nafdacRegNumber;
  final String batchNumber;
  final String ipfsMetadataHash;
  final DateTime manufactureDate;
  final DateTime expiryDate;
  final int historyLength;

  const VerifySummary({
    required this.isGenuine,
    required this.isExpired,
    required this.isRecalled,
    required this.currentOwner,
    required this.nafdacRegNumber,
    required this.batchNumber,
    required this.ipfsMetadataHash,
    required this.manufactureDate,
    required this.expiryDate,
    required this.historyLength,
  });

  /// Decode from the raw ABI-decoded list returned by web3dart.
  /// Struct field order matches VerifySummary in NafChain.sol:
  ///   [0] isGenuine, [1] isExpired, [2] isRecalled, [3] currentOwner,
  ///   [4] nafdacRegNumber, [5] batchNumber, [6] ipfsMetadataHash,
  ///   [7] manufactureDate, [8] expiryDate, [9] historyLength
  factory VerifySummary.fromList(List<dynamic> l) => VerifySummary(
    isGenuine:        l[0] as bool,
    isExpired:        l[1] as bool,
    isRecalled:       l[2] as bool,
    currentOwner:     (l[3] as EthereumAddress).hex,
    nafdacRegNumber:  l[4] as String,
    batchNumber:      l[5] as String,
    ipfsMetadataHash: l[6] as String,
    manufactureDate:  DateTime.fromMillisecondsSinceEpoch(
                        (l[7] as BigInt).toInt() * 1000),
    expiryDate:       DateTime.fromMillisecondsSinceEpoch(
                        (l[8] as BigInt).toInt() * 1000),
    historyLength:    (l[9] as BigInt).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'isGenuine':        isGenuine,
    'isExpired':        isExpired,
    'isRecalled':       isRecalled,
    'currentOwner':     currentOwner,
    'nafdacRegNumber':  nafdacRegNumber,
    'batchNumber':      batchNumber,
    'ipfsMetadataHash': ipfsMetadataHash,
    'manufactureDate':  manufactureDate.toIso8601String(),
    'expiryDate':       expiryDate.toIso8601String(),
    'historyLength':    historyLength,
  };

  factory VerifySummary.fromJson(Map<String, dynamic> j) => VerifySummary(
    isGenuine:        j['isGenuine'] as bool,
    isExpired:        j['isExpired'] as bool,
    isRecalled:       j['isRecalled'] as bool,
    currentOwner:     j['currentOwner'] as String,
    nafdacRegNumber:  j['nafdacRegNumber'] as String,
    batchNumber:      j['batchNumber'] as String,
    ipfsMetadataHash: j['ipfsMetadataHash'] as String,
    manufactureDate:  DateTime.parse(j['manufactureDate'] as String),
    expiryDate:       DateTime.parse(j['expiryDate'] as String),
    historyLength:    j['historyLength'] as int,
  );

  /// Convenience: returns false for a zero-address summary (token not found).
  bool get exists => currentOwner != '0x0000000000000000000000000000000000000000';
}

/// Maps to the contract's TraceEvent struct returned by getHistory().
/// Field order: [0] actor, [1] from, [2] to, [3] timestamp, [4] location, [5] notes
class TraceEvent {
  final String actor;
  final String from;
  final String to;
  final DateTime timestamp;
  final String location;
  final String notes;

  const TraceEvent({
    required this.actor,
    required this.from,
    required this.to,
    required this.timestamp,
    required this.location,
    required this.notes,
  });

  factory TraceEvent.fromList(List<dynamic> l) => TraceEvent(
    actor:     (l[0] as EthereumAddress).hex,
    from:      (l[1] as EthereumAddress).hex,
    to:        (l[2] as EthereumAddress).hex,
    timestamp: DateTime.fromMillisecondsSinceEpoch(
                 (l[3] as BigInt).toInt() * 1000),
    location:  l[4] as String,
    notes:     l[5] as String,
  );
}

/// Wraps the result of a verify call, including whether it came from cache.
class VerifyResult {
  final VerifySummary summary;
  final List<TraceEvent> history;
  final bool fromCache;

  const VerifyResult({
    required this.summary,
    required this.history,
    this.fromCache = false,
  });

  bool get isGenuine => summary.isGenuine;
}

// ─── Service ──────────────────────────────────────────────────────────────────

class BlockchainService {
  static const _rpcUrl      = 'https://rpc-mumbai.maticvigil.com';
  static const _cachePrefix = 'verify_cache_';

  late Web3Client _client;
  late DeployedContract _contract;
  bool _initialized = false;

  /// Initialise web3 client and load ABI from bundled asset.
  Future<void> init() async {
    if (_initialized) return;
    _client = Web3Client(_rpcUrl, http.Client());

    final abiJson = await rootBundle.loadString('assets/nafchain_abi.json');
    final decoded = jsonDecode(abiJson) as Map<String, dynamic>;
    final address = decoded['address'] as String;
    final abi     = jsonEncode(decoded['abi']);

    _contract = DeployedContract(
      ContractAbi.fromJson(abi, 'NafChain'),
      EthereumAddress.fromHex(address),
    );
    _initialized = true;
  }

  /// Verify a pack by tokenId.
  ///
  /// Calls the view function verify() — zero gas cost.
  /// On network failure falls back to the last cached result.
  /// Also fetches the full custody history via getHistory() in parallel.
  Future<VerifyResult> verify(BigInt tokenId) async {
    await init();
    try {
      // Call verify() and getHistory() in parallel.
      final results = await Future.wait([
        _client.call(
          contract: _contract,
          function: _contract.function('verify'),
          params: [tokenId],
        ),
        _client.call(
          contract: _contract,
          function: _contract.function('getHistory'),
          params: [tokenId],
        ),
      ]);

      // verify() returns a single tuple — web3dart wraps it as results[0][0]
      final summaryRaw = results[0][0] as List<dynamic>;
      final summary    = VerifySummary.fromList(summaryRaw);

      // getHistory() returns a dynamic[] of TraceEvent tuples
      final historyRaw = results[1][0] as List<dynamic>;
      final history    = historyRaw
          .map((e) => TraceEvent.fromList(e as List<dynamic>))
          .toList();

      // Cache for offline use
      await _cache(tokenId, summary);

      return VerifyResult(summary: summary, history: history);
    } catch (_) {
      return _fromCache(tokenId);
    }
  }

  Future<void> _cache(BigInt tokenId, VerifySummary summary) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_cachePrefix${tokenId.toString()}',
      jsonEncode(summary.toJson()),
    );
  }

  Future<VerifyResult> _fromCache(BigInt tokenId) async {
    final prefs  = await SharedPreferences.getInstance();
    final cached = prefs.getString('$_cachePrefix${tokenId.toString()}');
    if (cached == null) {
      // Nothing cached — return a "not found" summary
      return VerifyResult(
        summary: VerifySummary(
          isGenuine: false, isExpired: false, isRecalled: false,
          currentOwner: '0x0000000000000000000000000000000000000000',
          nafdacRegNumber: '', batchNumber: '', ipfsMetadataHash: '',
          manufactureDate: DateTime(0), expiryDate: DateTime(0),
          historyLength: 0,
        ),
        history: [],
        fromCache: true,
      );
    }
    return VerifyResult(
      summary:   VerifySummary.fromJson(
                   jsonDecode(cached) as Map<String, dynamic>),
      history:   [],   // history not cached — requires live call
      fromCache: true,
    );
  }

  void dispose() => _client.dispose();
}
