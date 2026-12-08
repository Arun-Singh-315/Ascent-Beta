import '../../../core/services/haptics.dart';
import 'dart:io';

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/app_chip.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_scaffold.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../models/vault_item_model.dart';
import '../providers/vault_providers.dart';
import '../services/vault_pattern_extractor.dart';
import 'cred_card_visual.dart';

const _idTypes = [
  'Aadhaar',
  'PAN Card',
  'Passport',
  'Driving License',
  'Voter ID',
  'National ID',
];

/// Add or edit a Vault item on a full page: one clear field per line with
/// its label above, roomy boxes, formatting as you type (card numbers in
/// fours, MM/YY, Aadhaar in fours, PAN in capitals), show/hide for secrets,
/// Next on the keyboard, and Paste to fill from copied text. The name is
/// optional: it is made from what you typed.
class VaultItemEditor extends ConsumerStatefulWidget {
  const VaultItemEditor({
    super.key,
    this.initialItem,
    this.initialCategory = VaultCategory.card,
  });

  final VaultItem? initialItem;
  final VaultCategory initialCategory;

  static Future<void> show(
    BuildContext context, {
    VaultItem? item,
    VaultCategory category = VaultCategory.card,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => VaultItemEditor(
        initialItem: item,
        initialCategory: item?.category ?? category,
      ),
    ),
  );

  @override
  ConsumerState<VaultItemEditor> createState() => _VaultItemEditorState();
}

class _VaultItemEditorState extends ConsumerState<VaultItemEditor> {
  late VaultCategory _kind = widget.initialCategory;
  final _title = TextEditingController();
  // Card
  final _cardNumber = TextEditingController();
  final _expiry = TextEditingController();
  final _cvv = TextEditingController();
  final _holder = TextEditingController();
  final _bank = TextEditingController();
  CredCardSkin? _skin;
  // ID
  String _idType = _idTypes.first;
  final _idNumber = TextEditingController();
  final _idHolder = TextEditingController();
  // Login
  final _website = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  // Note / document
  final _content = TextEditingController();
  final List<String> _media = [];

  bool _showCvv = false, _showPassword = false, _saving = false;
  final Map<String, String> _errors = {};
  final _picker = ImagePicker();

  List<TextEditingController> get _all => [
    _title,
    _cardNumber,
    _expiry,
    _cvv,
    _holder,
    _bank,
    _idNumber,
    _idHolder,
    _website,
    _username,
    _password,
    _content,
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(_changed);
    }
    final item = widget.initialItem;
    if (item == null) return;
    final f = item.fields;
    String s(String k) => f[k] as String? ?? '';
    _title.text = item.title;
    _kind = item.category;
    _media.addAll(item.mediaPaths);
    _cardNumber.text = VaultPatternExtractor.formatCardNumber(s('cardNumber'));
    _expiry.text = s('expiry');
    _cvv.text = s('cvv');
    _holder.text = s('cardholderName');
    _bank.text = s('bankName');
    final skin = f['skin'] as String?;
    _skin = CredCardSkin.values.where((k) => k.name == skin).firstOrNull;
    _idType = _idTypes.contains(s('docType')) ? s('docType') : _idTypes.first;
    _idNumber.text = s('docNumber');
    _idHolder.text = s('holderName');
    _website.text = s('website');
    _username.text = s('username');
    _password.text = s('password');
    _content.text = item.category == VaultCategory.document
        ? s('notes')
        : s('content');
  }

  void _changed() {
    if (_errors.isNotEmpty) _errors.clear();
    setState(() {});
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _pasteToFill() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (raw.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'Copy a card, SMS or ID text first, then tap Paste to fill.',
      );
      return;
    }
    final x = VaultPatternExtractor.extractPatterns(raw);
    var filled = 0;
    setState(() {
      if (x.cardNumber != null) {
        _kind = VaultCategory.card;
        _cardNumber.text = VaultPatternExtractor.formatCardNumber(
          x.cardNumber!,
        );
        filled++;
      }
      if (x.expiry != null) {
        _expiry.text = x.expiry!;
        filled++;
      }
      if (x.cvv != null) {
        _cvv.text = x.cvv!;
        filled++;
      }
      if (x.panNumber != null) {
        _kind = VaultCategory.idDoc;
        _idType = 'PAN Card';
        _idNumber.text = x.panNumber!;
        filled++;
      }
      if (x.aadhaarNumber != null) {
        _kind = VaultCategory.idDoc;
        _idType = 'Aadhaar';
        _idNumber.text = _groupDigits(x.aadhaarNumber!);
        filled++;
      }
      if (x.email != null) {
        _username.text = x.email!;
        filled++;
      }
    });
    AscentHaptics.mediumImpact();
    AscentSnackBar.show(
      context,
      message: filled == 0
          ? 'Nothing to fill from the copied text.'
          : 'Filled $filled ${filled == 1 ? 'field' : 'fields'}. Check them.',
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(source: source, imageQuality: 85);
      if (picked == null) return;
      final dir = Directory(
        p.join((await getApplicationDocumentsDirectory()).path, 'vault_media'),
      );
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final name =
          'vault_${DateTime.now().millisecondsSinceEpoch}_${p.basename(picked.path)}';
      final saved = await File(picked.path).copy(p.join(dir.path, name));
      if (mounted) setState(() => _media.add(saved.path));
    } catch (_) {
      if (mounted) {
        AscentSnackBar.error(context, message: 'Could not add that photo.');
      }
    }
  }

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// A name made from what was typed, when you leave Name empty.
  String _autoTitle() {
    switch (_kind) {
      case VaultCategory.card:
        final bank = _bank.text.trim();
        final brand = VaultPatternExtractor.detectCardBrand(
          _digits(_cardNumber.text),
        );
        return bank.isNotEmpty ? '$bank card' : '$brand card';
      case VaultCategory.idDoc:
        return _idType;
      case VaultCategory.login:
        final w = _website.text.trim();
        return w.isNotEmpty ? w : 'Login';
      case VaultCategory.document:
        return 'Document';
      case VaultCategory.note:
        final first = _content.text.trim().split('\n').first;
        return first.isEmpty
            ? 'Private note'
            : (first.length > 40 ? '${first.substring(0, 40)}…' : first);
    }
  }

  bool _validate() {
    final e = <String, String>{};
    switch (_kind) {
      case VaultCategory.card:
        final n = _digits(_cardNumber.text);
        if (n.isEmpty) {
          e['card'] = 'Enter the card number';
        } else if (!VaultPatternExtractor.isValidLuhn(n)) {
          e['card'] = 'This card number doesn’t look right. Check the digits.';
        }
        if (_expiry.text.trim().isNotEmpty &&
            !VaultPatternExtractor.isValidExpiry(_expiry.text.trim())) {
          e['expiry'] = 'Use MM/YY, e.g. 08/29';
        }
      case VaultCategory.idDoc:
        final n = _idNumber.text.trim();
        if (n.isEmpty) {
          e['id'] = 'Enter the document number';
        } else if (_idType == 'PAN Card' &&
            !VaultPatternExtractor.isValidPan(n)) {
          e['id'] = 'PAN looks like ABCDE1234F';
        } else if (_idType == 'Aadhaar' &&
            !VaultPatternExtractor.isValidAadhaar(_digits(n))) {
          e['id'] = 'Aadhaar has 12 digits and doesn’t start with 0 or 1';
        }
      case VaultCategory.login:
        final u = _username.text.trim();
        if (u.isEmpty && _password.text.isEmpty && _website.text.isEmpty) {
          e['login'] = 'Add at least a website, username or password';
        } else if (u.contains('@') && !VaultPatternExtractor.isValidEmail(u)) {
          e['login'] = 'Check the email address';
        }
      case VaultCategory.document:
        if (_media.isEmpty && _content.text.trim().isEmpty) {
          e['content'] = 'Add a photo of the document or a note';
        }
      case VaultCategory.note:
        if (_content.text.trim().isEmpty) e['content'] = 'Write your note';
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(e);
    });
    if (e.isNotEmpty) AscentHaptics.mediumImpact();
    return e.isEmpty;
  }

  Future<void> _save({bool another = false}) async {
    if (_saving || !_validate()) return;
    setState(() => _saving = true);
    AscentHaptics.lightImpact();
    final title = _title.text.trim().isEmpty
        ? _autoTitle()
        : _title.text.trim();
    final fields = <String, dynamic>{};
    String subtitle;
    switch (_kind) {
      case VaultCategory.card:
        final n = _digits(_cardNumber.text);
        final brand = VaultPatternExtractor.detectCardBrand(n);
        subtitle =
            '$brand •••• ${n.length >= 4 ? n.substring(n.length - 4) : n}';
        fields.addAll({
          'cardholderName': _holder.text.trim(),
          'cardNumber': n,
          'expiry': _expiry.text.trim(),
          'cvv': _cvv.text.trim(),
          'bankName': _bank.text.trim(),
          'cardBrand': brand,
          'skin': ?_skin?.name,
        });
      case VaultCategory.idDoc:
        final n = _idNumber.text.trim();
        subtitle = '$_idType • ${n.length > 4 ? n.substring(n.length - 4) : n}';
        fields.addAll({
          'docType': _idType,
          'docNumber': n,
          'holderName': _idHolder.text.trim(),
        });
      case VaultCategory.login:
        final u = _username.text.trim();
        subtitle = u.isNotEmpty ? u : _website.text.trim();
        fields.addAll({
          'website': _website.text.trim(),
          'username': u,
          'password': _password.text,
        });
      case VaultCategory.document:
        subtitle =
            '${_media.length} ${_media.length == 1 ? 'photo' : 'photos'}';
        fields['notes'] = _content.text.trim();
      case VaultCategory.note:
        subtitle = 'Private note';
        fields['content'] = _content.text.trim();
    }
    final storage = ref.read(vaultStorageServiceProvider);
    final now = DateTime.now();
    final old = widget.initialItem;
    if (old != null) {
      await storage.updateItem(
        old.copyWith(
          title: title,
          category: _kind,
          subtitle: subtitle,
          fields: fields,
          mediaPaths: _media,
          updatedAt: now,
        ),
      );
    } else {
      await storage.insertItem(
        VaultItem(
          title: title,
          category: _kind,
          subtitle: subtitle,
          fields: fields,
          mediaPaths: _media,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    if (!mounted) return;
    if (another) {
      // Ready for the next one of the same kind: fields cleared, focus on
      // the first field.
      for (final c in _all) {
        c.clear();
      }
      setState(() {
        _media.clear();
        _skin = null;
        _saving = false;
        _errors.clear();
      });
      AscentSnackBar.show(context, message: '$title saved. Add the next one.');
      return;
    }
    Navigator.of(context).pop();
    AscentSnackBar.show(context, message: 'Saved to Vault');
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final editing = widget.initialItem != null;
    return AscentScaffold(
      title: editing ? 'Edit ${_kind.shortName.toLowerCase()}' : 'Add to Vault',
      backgroundColor: t.canvas,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              key: const ValueKey('vault_editor_form'),
              physics: const BouncingScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (!editing) ...[
                  _KindPicker(
                    selected: _kind,
                    onChanged: (k) => setState(() {
                      AscentHaptics.selectionClick();
                      _kind = k;
                      _errors.clear();
                    }),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AscentButton.tonal(
                      key: const ValueKey('vault_paste_fill'),
                      label: 'Paste to fill',
                      icon: AppIcons.contentPaste,
                      compact: true,
                      onPressed: _pasteToFill,
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                ...switch (_kind) {
                  VaultCategory.card => _cardFields(),
                  VaultCategory.idDoc => _idFields(),
                  VaultCategory.login => _loginFields(),
                  VaultCategory.document => _documentFields(),
                  VaultCategory.note => _noteFields(),
                },
                _Field(
                  label: 'Name (optional)',
                  child: AppTextField(
                    key: const ValueKey('vault_title'),
                    controller: _title,
                    hintText: _autoTitle(),
                    prefixIcon: const Icon(AppIcons.labelOutline, size: 20),
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                  ),
                ),
                if (_kind != VaultCategory.document) ...[
                  const SizedBox(height: 8),
                  _Photos(
                    media: _media,
                    onAdd: _pickImage,
                    onRemove: (i) => setState(() => _media.removeAt(i)),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  if (!editing) ...[
                    Expanded(
                      child: AscentButton.tonal(
                        key: const ValueKey('vault_save_another'),
                        label: 'Save, add another',
                        expanded: true,
                        onPressed: _saving ? null : () => _save(another: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: AscentButton.primary(
                      key: const ValueKey('vault_save'),
                      label: editing ? 'Save changes' : 'Save',
                      icon: AppIcons.lock,
                      expanded: true,
                      loading: _saving,
                      onPressed: _saving ? null : _save,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _eye(bool shown, VoidCallback onTap, String what) => IconButton(
    tooltip: shown ? 'Hide $what' : 'Show $what',
    icon: Icon(shown ? AppIcons.visibilityOff : AppIcons.visibility, size: 20),
    onPressed: onTap,
  );

  List<Widget> _cardFields() {
    final n = _digits(_cardNumber.text);
    final brand = n.isEmpty ? '' : VaultPatternExtractor.detectCardBrand(n);
    return [
      CredCardVisual(
        bankName: _bank.text.trim().isEmpty ? 'Your bank' : _bank.text.trim(),
        cardTier: '',
        cardholderName: _holder.text.trim().isEmpty
            ? 'YOUR NAME'
            : _holder.text.trim().toUpperCase(),
        cardNumber: _cardNumber.text,
        expiryDate: _expiry.text.trim().isEmpty ? 'MM/YY' : _expiry.text,
        cardBrand: VaultPatternExtractor.detectCardBrand(n),
        skin: _skin,
        showActions: false,
      ),
      const SizedBox(height: 12),
      _SkinPicker(selected: _skin, onChanged: (s) => setState(() => _skin = s)),
      const SizedBox(height: 20),
      _Field(
        label: 'Card number',
        error: _errors['card'],
        child: AppTextField(
          key: const ValueKey('vault_card_number'),
          controller: _cardNumber,
          autofocus: widget.initialItem == null,
          hintText: '1234 5678 9012 3456',
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          inputFormatters: [_GroupFormatter(maxDigits: 19)],
          prefixIcon: const Icon(AppIcons.creditCard, size: 20),
          suffixIcon: brand.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      brand,
                      style: AscentTextStyles.meta.copyWith(
                        color: context.tokens.action,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
        ),
      ),
      LayoutBuilder(
        builder: (context, box) {
          final expiry = _Field(
            label: 'Expiry',
            error: _errors['expiry'],
            child: AppTextField(
              key: const ValueKey('vault_expiry'),
              controller: _expiry,
              hintText: 'MM/YY',
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [_ExpiryFormatter()],
              prefixIcon: const Icon(AppIcons.calendarToday, size: 20),
            ),
          );
          final cvv = _Field(
            label: 'CVV',
            child: AppTextField(
              key: const ValueKey('vault_cvv'),
              controller: _cvv,
              hintText: '•••',
              obscureText: !_showCvv,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              prefixIcon: const Icon(AppIcons.security, size: 20),
              suffixIcon: _eye(
                _showCvv,
                () => setState(() => _showCvv = !_showCvv),
                'CVV',
              ),
            ),
          );
          // Side by side when there is room; stacked on narrow phones.
          if (box.maxWidth < 340) return Column(children: [expiry, cvv]);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: expiry),
              const SizedBox(width: 12),
              Expanded(child: cvv),
            ],
          );
        },
      ),
      _Field(
        label: 'Name on card',
        child: AppTextField(
          key: const ValueKey('vault_holder'),
          controller: _holder,
          hintText: 'As printed on the card',
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(AppIcons.personOutline, size: 20),
        ),
      ),
      _Field(
        label: 'Bank (optional)',
        child: AppTextField(
          key: const ValueKey('vault_bank'),
          controller: _bank,
          hintText: 'e.g. HDFC Bank',
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(AppIcons.accountBalance, size: 20),
        ),
      ),
    ];
  }

  List<Widget> _idFields() {
    final aadhaar = _idType == 'Aadhaar';
    final pan = _idType == 'PAN Card';
    return [
      _Field(
        label: 'Type',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final type in _idTypes)
              AppChip(
                key: ValueKey('vault_id_$type'),
                label: type,
                isSelected: _idType == type,
                onTap: () => setState(() {
                  AscentHaptics.selectionClick();
                  _idType = type;
                  _idNumber.clear();
                }),
              ),
          ],
        ),
      ),
      _Field(
        label: '$_idType number',
        error: _errors['id'],
        child: AppTextField(
          key: const ValueKey('vault_id_number'),
          controller: _idNumber,
          autofocus: widget.initialItem == null,
          hintText: aadhaar
              ? '1234 5678 9012'
              : pan
              ? 'ABCDE1234F'
              : 'As printed on the document',
          keyboardType: aadhaar ? TextInputType.number : TextInputType.text,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          inputFormatters: aadhaar
              ? [_GroupFormatter(maxDigits: 12)]
              : pan
              ? [_UpperFormatter(), LengthLimitingTextInputFormatter(10)]
              : [_UpperFormatter()],
          prefixIcon: const Icon(AppIcons.badge, size: 20),
        ),
      ),
      _Field(
        label: 'Name on document',
        child: AppTextField(
          key: const ValueKey('vault_id_holder'),
          controller: _idHolder,
          hintText: 'Full name as printed',
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(AppIcons.personOutline, size: 20),
        ),
      ),
    ];
  }

  List<Widget> _loginFields() {
    final pw = _password.text;
    final strength = VaultPatternExtractor.calculatePasswordStrength(pw);
    final t = context.tokens;
    final (word, color) = strength >= 80
        ? ('Strong', t.success)
        : strength >= 50
        ? ('Okay', t.warning)
        : ('Weak', t.danger);
    final strengthRow = Row(
      children: [
        if (pw.isNotEmpty) ...[
          SizedBox(
            width: 64,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (strength / 100).clamp(.05, 1.0),
                minHeight: 4,
                color: color,
                backgroundColor: t.separator,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(word, style: AscentTextStyles.meta.copyWith(color: color)),
        ],
        const Spacer(),
        AscentButton.ghost(
          key: const ValueKey('vault_generate'),
          label: 'Generate',
          icon: AppIcons.autoAwesome,
          compact: true,
          onPressed: () {
            AscentHaptics.lightImpact();
            setState(() {
              _password.text = VaultPatternExtractor.generatePassword();
              _showPassword = true;
            });
          },
        ),
      ],
    );
    return [
      _Field(
        label: 'Website or app',
        error: _errors['login'],
        child: AppTextField(
          key: const ValueKey('vault_website'),
          controller: _website,
          autofocus: widget.initialItem == null,
          hintText: 'e.g. github.com',
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(AppIcons.language, size: 20),
        ),
      ),
      _Field(
        label: 'Username or email',
        child: AppTextField(
          key: const ValueKey('vault_username'),
          controller: _username,
          hintText: 'e.g. you@mail.com',
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(AppIcons.alternateEmail, size: 20),
        ),
      ),
      _Field(
        label: 'Password',
        footer: strengthRow,
        child: AppTextField(
          key: const ValueKey('vault_password'),
          controller: _password,
          hintText: 'Type or generate one',
          obscureText: !_showPassword,
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(AppIcons.lockOutline, size: 20),
          suffixIcon: _eye(
            _showPassword,
            () => setState(() => _showPassword = !_showPassword),
            'password',
          ),
        ),
      ),
    ];
  }

  List<Widget> _documentFields() => [
    _Photos(
      media: _media,
      onAdd: _pickImage,
      onRemove: (i) => setState(() => _media.removeAt(i)),
      error: _errors['content'],
      title: 'Photos of the document',
    ),
    const SizedBox(height: 8),
    _Field(
      label: 'Note (optional)',
      child: AppTextField(
        key: const ValueKey('vault_content'),
        controller: _content,
        hintText: 'e.g. Policy renews every March',
        minLines: 3,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        prefixIcon: const Icon(AppIcons.notes, size: 20),
      ),
    ),
  ];

  List<Widget> _noteFields() => [
    _Field(
      label: 'Note',
      error: _errors['content'],
      child: AppTextField(
        key: const ValueKey('vault_content'),
        controller: _content,
        autofocus: widget.initialItem == null,
        hintText: 'e.g. Locker code, recovery words…',
        minLines: 6,
        maxLines: 14,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
      ),
    ),
  ];
}

String _groupDigits(String raw, {int max = 19}) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  final cut = d.length > max ? d.substring(0, max) : d;
  final b = StringBuffer();
  for (var i = 0; i < cut.length; i++) {
    if (i > 0 && i % 4 == 0) b.write(' ');
    b.write(cut[i]);
  }
  return b.toString();
}

/// Digits only, shown in groups of four (cards, Aadhaar).
class _GroupFormatter extends TextInputFormatter {
  _GroupFormatter({required this.maxDigits});
  final int maxDigits;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    final text = _groupDigits(v.text, max: maxDigits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// MM/YY: the slash appears by itself after the month.
class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    var d = v.text.replaceAll(RegExp(r'\D'), '');
    if (d.length > 4) d = d.substring(0, 4);
    // Deleting the slash deletes the digit before it.
    final deleting = v.text.length < old.text.length;
    String text;
    if (d.length > 2) {
      text = '${d.substring(0, 2)}/${d.substring(2)}';
    } else if (d.length == 2 && !deleting) {
      text = '$d/';
    } else {
      text = d;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _UpperFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) =>
      v.copyWith(text: v.text.toUpperCase());
}

/// A label above the box, the box, then an error or a footer below.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.child,
    this.error,
    this.footer,
  });
  final String label;
  final Widget child;
  final String? error;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              label,
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          child,
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 6),
              child: Text(
                error!,
                style: AscentTextStyles.meta.copyWith(color: t.danger),
              ),
            ),
          ?footer,
        ],
      ),
    );
  }
}

class _KindPicker extends StatelessWidget {
  const _KindPicker({required this.selected, required this.onChanged});
  final VaultCategory selected;
  final ValueChanged<VaultCategory> onChanged;

  static IconData _icon(VaultCategory c) => switch (c) {
    VaultCategory.card => AppIcons.creditCard,
    VaultCategory.idDoc => AppIcons.badge,
    VaultCategory.login => AppIcons.key,
    VaultCategory.document => AppIcons.description,
    VaultCategory.note => AppIcons.notes,
  };

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final c in VaultCategory.values)
        AppChip(
          key: ValueKey('vault_kind_${c.name}'),
          label: c.shortName,
          icon: _icon(c),
          isSelected: c == selected,
          onTap: () => onChanged(c),
        ),
    ],
  );
}

class _SkinPicker extends StatelessWidget {
  const _SkinPicker({required this.selected, required this.onChanged});
  final CredCardSkin? selected;
  final ValueChanged<CredCardSkin?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget dot({
      required bool on,
      required String label,
      required VoidCallback onTap,
      Gradient? gradient,
      Color? color,
      Key? key,
    }) => Semantics(
      button: true,
      selected: on,
      label: 'Card colour $label',
      excludeSemantics: true,
      child: InkResponse(
        key: key,
        onTap: () {
          AscentHaptics.selectionClick();
          onTap();
        },
        radius: 24,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: on ? 32 : 26,
              height: on ? 32 : 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: gradient,
                color: color,
                border: Border.all(
                  color: on ? t.action : t.separator,
                  width: on ? 2 : 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          dot(
            key: const ValueKey('vault_skin_auto'),
            on: selected == null,
            label: 'automatic',
            color: t.recessed,
            onTap: () => onChanged(null),
          ),
          for (final s in CredCardSkin.values)
            dot(
              key: ValueKey('vault_skin_${s.name}'),
              on: selected == s,
              label: s.label,
              gradient: LinearGradient(colors: s.gradientColors),
              onTap: () => onChanged(s),
            ),
        ],
      ),
    );
  }
}

class _Photos extends StatelessWidget {
  const _Photos({
    required this.media,
    required this.onAdd,
    required this.onRemove,
    this.error,
    this.title = 'Photos (optional)',
  });
  final List<String> media;
  final ValueChanged<ImageSource> onAdd;
  final ValueChanged<int> onRemove;
  final String? error;
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _Field(
      label: title,
      error: error,
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, path) in media.indexed)
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(path),
                    width: 88,
                    height: 88,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 88,
                      height: 88,
                      color: t.recessed,
                      child: Icon(AppIcons.brokenImage, color: t.labelTertiary),
                    ),
                  ),
                ),
                Positioned(
                  top: -6,
                  right: -6,
                  child: AscentButton.icon(
                    icon: AppIcons.close,
                    tooltip: 'Remove photo',
                    onPressed: () => onRemove(i),
                  ),
                ),
              ],
            ),
          AscentButton.tonal(
            key: const ValueKey('vault_add_camera'),
            label: 'Take photo',
            icon: AppIcons.cameraAlt,
            compact: true,
            onPressed: () => onAdd(ImageSource.camera),
          ),
          AscentButton.tonal(
            key: const ValueKey('vault_add_gallery'),
            label: 'From gallery',
            icon: AppIcons.photoLibrary,
            compact: true,
            onPressed: () => onAdd(ImageSource.gallery),
          ),
        ],
      ),
    );
  }
}
