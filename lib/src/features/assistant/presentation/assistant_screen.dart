import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/user_error_message.dart';
import '../../../core/widgets/app_drawer.dart';
import '../data/assistant_models.dart';
import '../state/assistant_notifier.dart';
import 'widgets/approval_draft_card.dart';
import 'widgets/assistant_answer_view.dart';
import 'widgets/assistant_briefing_card.dart';
import 'widgets/assistant_card_parts.dart';
import 'widgets/assistant_follow_up_widgets.dart';
import 'widgets/delivery_draft_card.dart';
import 'widgets/expense_draft_card.dart';
import 'widgets/inventory_count_draft_card.dart';
import 'widgets/journey_note_draft_card.dart';
import 'widgets/label_order_draft_card.dart';
import 'widgets/monthly_payment_draft_card.dart';
import 'widgets/new_lead_draft_card.dart';
import 'widgets/order_note_draft_card.dart';
import 'widgets/production_draft_card.dart';
import 'widgets/purchase_draft_card.dart';
import 'widgets/purchase_request_draft_card.dart';
import 'widgets/roster_change_draft_card.dart';
import 'widgets/sales_order_draft_card.dart';
import 'widgets/stock_transfer_draft_card.dart';
import 'widgets/supplier_payment_draft_card.dart';
import 'widgets/task_draft_card.dart';
import 'widgets/undo_draft_card.dart';

/// Staff Assistant: a voice note, typed text or an invoice photo becomes a
/// draft the user edits and confirms. Nothing is posted until Confirm.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.requestId});

  /// `/assistant?request=AST-…` (the WhatsApp link): the request to open.
  final String? requestId;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _text = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _openLinkedRequest();
  }

  @override
  void didUpdateWidget(covariant AssistantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestId != widget.requestId) _openLinkedRequest();
  }

  void _openLinkedRequest() {
    final request = widget.requestId?.trim() ?? '';
    if (request.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifier.loadRequest(request);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  AssistantNotifier get _notifier =>
      ref.read(assistantNotifierProvider.notifier);

  String _typedText() {
    final text = _text.text.trim();
    return text;
  }

  Future<void> _sendText() async {
    final text = _typedText();
    if (text.isEmpty) {
      _notifier.sendText('');
      return;
    }
    FocusScope.of(context).unfocus();
    _text.clear();
    await _notifier.sendText(text);
  }

  Future<void> _toggleMic(AssistantState state) async {
    if (state.phase == AssistantPhase.recording) {
      final text = _typedText();
      _text.clear();
      await _notifier.stopRecordingAndSend(text: text.isEmpty ? null : text);
    } else {
      FocusScope.of(context).unfocus();
      await _notifier.startRecording();
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    XFile? file;
    try {
      file = await _picker.pickImage(
        source: source,
        maxWidth: 2000,
        imageQuality: 80,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.userErrorMessage(e))),
      );
      return;
    }
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final text = _typedText();
    _text.clear();
    await _notifier.sendImage(
      bytes,
      mime: _imageMime(file),
      text: text.isEmpty ? null : text,
    );
  }

  static String _imageMime(XFile file) {
    final declared = file.mimeType;
    if (declared != null && declared.startsWith('image/')) return declared;
    final name = file.name.toLowerCase();
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.webp')) return 'image/webp';
    if (name.endsWith('.heic')) return 'image/heic';
    return 'image/jpeg';
  }

  String _errorText(Object error) {
    final l10n = context.l10n;
    if (error is AssistantLocalError) {
      switch (error) {
        case AssistantLocalError.micPermissionDenied:
          return l10n.assistantMicDenied;
        case AssistantLocalError.recordingFailed:
          return l10n.assistantRecordingFailed;
        case AssistantLocalError.recordingTooShort:
          return l10n.assistantRecordingTooShort;
        case AssistantLocalError.recordingEmpty:
          return l10n.assistantRecordingEmpty;
        case AssistantLocalError.audioTooLarge:
          return l10n.assistantAudioTooLarge;
        case AssistantLocalError.imageEmpty:
          return l10n.assistantImageEmpty;
        case AssistantLocalError.imageTooLarge:
          return l10n.assistantImageTooLarge;
        case AssistantLocalError.nothingToSend:
          return l10n.assistantNothingToSend;
        case AssistantLocalError.draftIncomplete:
          return l10n.assistantDraftIncomplete;
        case AssistantLocalError.requestClosed:
          return l10n.assistantRequestClosed;
      }
    }
    // The server's own reason (a gate, a duplicate bill, a shortage) is what
    // the user needs to fix the draft; fall back to the safe presenter.
    return detailedServerMessage(error) ?? context.userErrorMessage(error);
  }

  String _kindLabel(String kind) {
    final l10n = context.l10n;
    switch (kind) {
      case AssistantKind.purchaseInvoice:
        return l10n.assistantKindPurchase;
      case AssistantKind.expense:
        return l10n.assistantKindExpense;
      case AssistantKind.production:
        return l10n.assistantKindProduction;
      case AssistantKind.inventoryCount:
        return l10n.assistantKindCount;
      case AssistantKind.purchaseRequest:
        return l10n.assistantKindRequest;
      case AssistantKind.supplierPayment:
        return l10n.assistantKindPaySupplier;
      case AssistantKind.stockTransfer:
        return l10n.assistantKindSendStock;
      case AssistantKind.stockQuestion:
        return l10n.assistantKindAsk;
      case AssistantKind.monthlyPayment:
        return l10n.assistantKindMonthlyPay;
      case AssistantKind.journeyNote:
        return l10n.assistantKindJourneyNote;
      case AssistantKind.newLead:
        return l10n.assistantKindNewLead;
      case AssistantKind.task:
        return l10n.assistantKindTask;
      case AssistantKind.orderNote:
        return l10n.assistantKindOrderNote;
      case AssistantKind.labelOrder:
        return l10n.assistantKindLabelOrder;
      case AssistantKind.rosterChange:
        return l10n.assistantKindRoster;
      case AssistantKind.businessQuestion:
        return l10n.assistantKindBusiness;
      case AssistantKind.ask:
        return l10n.assistantKindAskAnything;
      case AssistantKind.approval:
        return l10n.assistantKindApproval;
      case AssistantKind.undo:
        return l10n.assistantKindUndo;
      case AssistantKind.delivery:
        return l10n.assistantKindDelivery;
      case AssistantKind.salesOrder:
        return l10n.assistantKindSalesOrder;
      default:
        return kind;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(assistantNotifierProvider);

    ref.listen<AssistantState>(assistantNotifierProvider, (prev, next) {
      if (next.error != null && next.errorSerial != (prev?.errorSerial ?? 0)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(_errorText(next.error!))));
      }
    });

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: Text(l10n.assistantTitle),
        actions: [
          IconButton(
            key: const ValueKey('assistant-speaker'),
            tooltip: state.speakerOn
                ? l10n.assistantSpeakerOn
                : l10n.assistantSpeakerOff,
            icon: Icon(
              state.speakerOn ? Icons.volume_up : Icons.volume_off_outlined,
            ),
            onPressed: () => _notifier.setSpeaker(!state.speakerOn),
          ),
          if (state.phase == AssistantPhase.answer ||
              state.phase == AssistantPhase.done)
            IconButton(
              tooltip: l10n.assistantNewRequest,
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: _notifier.reset,
            ),
        ],
      ),
      body: SafeArea(child: _buildBody(context, state)),
    );
  }

  Widget _buildBody(BuildContext context, AssistantState state) {
    final l10n = context.l10n;
    if (state.bootstrapLoading && state.bootstrap == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.bootstrap == null) {
      return _CenteredMessage(
        icon: Icons.cloud_off_outlined,
        text: state.bootstrapError == null
            ? l10n.assistantLoadFailed
            : '${l10n.assistantLoadFailed}\n'
                '${context.userErrorMessage(state.bootstrapError)}',
        action: FilledButton.tonal(
          onPressed: () => _notifier.loadBootstrap(),
          child: Text(l10n.commonRetry),
        ),
      );
    }
    final boot = state.bootstrap!;
    if (!boot.hasAnyKind) {
      return _CenteredMessage(
        icon: Icons.lock_outline,
        text: l10n.assistantNoKinds,
      );
    }

    final showInput =
        state.acceptsInput || state.phase == AssistantPhase.recording;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              if (showInput && state.followUpIndex == null)
                _buildSelectors(context, state, boot),
              if (state.briefing != null)
                AssistantBriefingCard(
                  briefing: state.briefing!,
                  onClose: _notifier.closeBriefing,
                ),
              if (state.phase == AssistantPhase.idle &&
                  state.result == null &&
                  state.briefing == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    l10n.assistantIntro,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              if (state.sentImage != null &&
                  state.phase != AssistantPhase.done)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      state.sentImage!,
                      height: 140,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              if (state.phase == AssistantPhase.sending)
                _BusyCard(text: l10n.assistantSending),
              if (state.result?.transcript != null &&
                  state.phase != AssistantPhase.done)
                _TranscriptCard(text: state.result!.transcript!),
              for (var i = 0; i < state.cards.length; i++)
                ..._buildCard(context, state, boot, i),
            ],
          ),
        ),
        if (showInput) _buildInputBar(context, state),
      ],
    );
  }

  Widget _buildSelectors(
    BuildContext context,
    AssistantState state,
    AssistantBootstrap boot,
  ) {
    final l10n = context.l10n;
    final enabled = state.phase != AssistantPhase.recording;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (boot.posProfiles.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DropdownButtonFormField<String>(
              key: ValueKey('ast-profile-${state.posProfile}'),
              initialValue: state.posProfile,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.assistantBranchLabel,
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final p in boot.posProfiles)
                  DropdownMenuItem(value: p.name, child: Text(p.name)),
              ],
              onChanged: !enabled
                  ? null
                  : (v) {
                      if (v != null) _notifier.selectPosProfile(v);
                    },
            ),
          ),
        Wrap(
          spacing: 6,
          runSpacing: 0,
          children: [
            ActionChip(
              key: const ValueKey('assistant-briefing'),
              label: Text(l10n.assistantBriefingChip),
              avatar: state.briefingLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wb_sunny_outlined, size: 16),
              onPressed: enabled && state.acceptsInput && !state.briefingLoading
                  ? _notifier.loadBriefing
                  : null,
            ),
            ChoiceChip(
              label: Text(l10n.assistantKindAuto),
              avatar: const Icon(Icons.auto_awesome, size: 16),
              selected: state.selectedKind == null,
              onSelected: enabled ? (_) => _notifier.selectKind(null) : null,
            ),
            for (final kind in boot.allowedKinds)
              ChoiceChip(
                label: Text(_kindLabel(kind)),
                selected: state.selectedKind == kind,
                onSelected: enabled
                    ? (sel) => _notifier.selectKind(sel ? kind : null)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// One action of the note: warnings, "n of m", then the card itself.
  List<Widget> _buildCard(
    BuildContext context,
    AssistantState state,
    AssistantBootstrap boot,
    int index,
  ) {
    final card = state.cards[index];
    if (card.status == AssistantCardStatus.discarded) return const [];
    final total = state.cards.length;
    final pending = state.cards.any((c) => c.isPending);
    final confirmedIndexes = [
      for (var i = 0; i < total; i++)
        if (state.cards[i].status == AssistantCardStatus.confirmed) i,
    ];
    return [
      if (card.status != AssistantCardStatus.confirmed)
        for (final w in card.result.warnings) _WarningBox(text: w),
      if (total > 1)
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: Text(
            context.l10n.assistantCardOf(index + 1, total),
            key: ValueKey('card-of-$index'),
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      switch (card.status) {
        AssistantCardStatus.answered =>
          AssistantAnswerView(result: card.result),
        AssistantCardStatus.confirmed => _DoneCard(
            result: card.confirmResult!,
            onNew: _notifier.reset,
            showNew: !pending && confirmedIndexes.last == index,
          ),
        _ => _buildDraft(context, state, boot, index),
      },
      if (card.result.askBack != null &&
          (card.status == AssistantCardStatus.draft ||
              card.status == AssistantCardStatus.answered))
        AssistantAskBackBox(
          key: ValueKey('ask-back-$index'),
          question: card.result.askBack!,
          recording: _recordingFor(state, index),
          enabled: _canVoiceFollowUp(state, index),
          onTap: () => _toggleFollowUp(state, index),
        ),
    ];
  }

  bool _recordingFor(AssistantState state, int index) =>
      state.phase == AssistantPhase.recording && state.followUpIndex == index;

  /// The mic of card [index] works when nothing else is recording or being
  /// sent (its own recording can always be stopped).
  bool _canVoiceFollowUp(AssistantState state, int index) =>
      _recordingFor(state, index) ||
      (!state.isBusy && state.phase != AssistantPhase.recording);

  Future<void> _toggleFollowUp(AssistantState state, int index) async {
    if (_recordingFor(state, index)) {
      await _notifier.stopRecordingAndSend();
    } else {
      FocusScope.of(context).unfocus();
      await _notifier.startFollowUpRecording(index);
    }
  }

  Widget _buildDraft(
    BuildContext context,
    AssistantState state,
    AssistantBootstrap boot,
    int index,
  ) {
    final l10n = context.l10n;
    final cardState = state.cards[index];
    final draft = cardState.draft!;
    final confirming = cardState.status == AssistantCardStatus.confirming;
    final enabled = !confirming;
    void update(AssistantDraft d) => _notifier.updateDraft(d, index: index);
    final Widget card = switch (draft) {
      PurchaseDraft d => PurchaseDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      ExpenseDraft d => ExpenseDraftCard(
          draft: d,
          enabled: enabled,
          paymentSources: boot.expensePaymentSources,
          onChanged: update,
        ),
      PurchaseRequestDraft d => PurchaseRequestDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      SupplierPaymentDraft d => SupplierPaymentDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      StockTransferDraft d => StockTransferDraftCard(
          draft: d,
          enabled: enabled,
          options: boot.transfer,
          onChanged: update,
        ),
      ProductionDraft d => ProductionDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      InventoryCountDraft d => InventoryCountDraftCard(
          draft: d,
          enabled: enabled,
          posProfiles: boot.posProfiles,
          onChanged: update,
        ),
      MonthlyPaymentDraft d => MonthlyPaymentDraftCard(
          draft: d,
          enabled: enabled,
          sources: boot.monthlyPaymentSources,
          onChanged: update,
        ),
      JourneyNoteDraft d => JourneyNoteDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      NewLeadDraft d => NewLeadDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      TaskDraft d => TaskDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      OrderNoteDraft d => OrderNoteDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      LabelOrderDraft d => LabelOrderDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      RosterChangeDraft d => RosterChangeDraftCard(
          draft: d,
          enabled: enabled,
          options: boot.roster,
          preview: d.preview ?? cardState.result.preview,
          onChanged: update,
        ),
      ApprovalDraft d => ApprovalDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      UndoDraft d => UndoDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      DeliveryDraft d => DeliveryDraftCard(
          draft: d,
          enabled: enabled,
          onChanged: update,
        ),
      SalesOrderDraft d => SalesOrderDraftCard(
          draft: d,
          enabled: enabled,
          profiles: boot.salesOrderProfiles,
          onChanged: update,
        ),
    };
    return Card(
      margin: const EdgeInsets.only(top: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Keyed by request so a new draft never inherits the old one's
            // text controllers.
            Listener(
              onPointerDown: (_) => _notifier.stopSpeaking(),
              child: KeyedSubtree(
                key: ValueKey('draft-${cardState.result.request}'),
                child: card,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AssistantEditByVoiceButton(
                key: ValueKey('edit-voice-$index'),
                recording: _recordingFor(state, index),
                enabled: !confirming && _canVoiceFollowUp(state, index),
                onTap: () => _toggleFollowUp(state, index),
              ),
            ),
            const SizedBox(height: 12),
            if (cardState.confirmError != null && !confirming)
              _ConfirmErrorBox(text: _errorText(cardState.confirmError!)),
            if (!draft.isComplete)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  l10n.assistantDraftIncomplete,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: kAssistantWarnColor),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: confirming
                        ? null
                        : () => _notifier.discard(index: index),
                    icon: const Icon(Icons.close),
                    label: Text(l10n.assistantDiscard),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    key: ValueKey('confirm-$index'),
                    style: draft is UndoDraft
                        ? FilledButton.styleFrom(
                            backgroundColor: Colors.red.shade700,
                            foregroundColor: Colors.white,
                          )
                        : null,
                    onPressed: confirming || !draft.isComplete
                        ? null
                        : () => _notifier.confirm(index: index),
                    icon: confirming
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check),
                    label: Text(
                      confirming
                          ? l10n.assistantConfirming
                          : (cardState.confirmError != null
                              ? l10n.assistantTryAgain
                              : (draft is UndoDraft
                                  ? l10n.assistantUndoConfirm
                                  : l10n.commonConfirm)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar(BuildContext context, AssistantState state) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final recording = state.phase == AssistantPhase.recording;
    final canType = state.acceptsInput;
    return Material(
      elevation: 6,
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MicButton(
              recording: recording,
              seconds: state.recordingSeconds,
              maxSeconds: state.maxAudioSeconds,
              onTap: () => _toggleMic(state),
              onCancel: _notifier.cancelRecording,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (!kIsWeb)
                  IconButton(
                    tooltip: l10n.assistantCamera,
                    icon: const Icon(Icons.photo_camera_outlined),
                    onPressed:
                        canType ? () => _pickImage(ImageSource.camera) : null,
                  ),
                IconButton(
                  tooltip: l10n.assistantGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  onPressed:
                      canType ? () => _pickImage(ImageSource.gallery) : null,
                ),
                Expanded(
                  child: TextField(
                    controller: _text,
                    enabled: canType || recording,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: canType ? (_) => _sendText() : null,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: l10n.assistantTextHint,
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(20)),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.assistantSend,
                  // Flips with the reading direction.
                  icon: const Icon(Icons.send),
                  onPressed: canType ? _sendText : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _clock(int seconds) {
  final m = seconds ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.recording,
    required this.seconds,
    required this.maxSeconds,
    required this.onTap,
    required this.onCancel,
  });

  final bool recording;
  final int seconds;
  final int maxSeconds;
  final VoidCallback onTap;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = recording ? Colors.red.shade600 : theme.colorScheme.primary;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 48,
          child: recording
              ? IconButton(
                  tooltip: l10n.assistantRecordCancel,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onCancel,
                )
              : null,
        ),
        const SizedBox(width: 12),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: recording ? l10n.assistantRecordStop : l10n.assistantRecordStart,
              child: Material(
                color: color,
                shape: const CircleBorder(),
                elevation: recording ? 6 : 2,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onTap,
                  child: SizedBox(
                    width: 72,
                    height: 72,
                    child: Icon(
                      recording ? Icons.stop_rounded : Icons.mic,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              recording
                  ? '${_clock(seconds)} / ${_clock(maxSeconds)}'
                  : l10n.assistantRecordStart,
              textDirection: recording ? TextDirection.ltr : null,
              style: theme.textTheme.bodySmall?.copyWith(
                color: recording ? color : theme.colorScheme.onSurfaceVariant,
                fontWeight: recording ? FontWeight.w600 : null,
              ),
            ),
            if (recording)
              Text(
                l10n.assistantRecordStop,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
        const SizedBox(width: 12),
        const SizedBox(width: 48),
      ],
    );
  }
}

class _BusyCard extends StatelessWidget {
  const _BusyCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

class _TranscriptCard extends StatelessWidget {
  const _TranscriptCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.record_voice_over_outlined,
                  size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                context.l10n.assistantTranscriptLabel,
                style: theme.textTheme.labelMedium,
              ),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(text),
        ],
      ),
    );
  }
}

class _WarningBox extends StatelessWidget {
  const _WarningBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: kAssistantWarnFill,
        border: Border.all(color: kAssistantWarnColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: kAssistantWarnColor),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// Why the last confirm failed; the card below stays editable (G4).
class _ConfirmErrorBox extends StatelessWidget {
  const _ConfirmErrorBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _DoneCard extends StatelessWidget {
  const _DoneCard({
    required this.result,
    required this.onNew,
    this.showNew = true,
  });

  final AssistantConfirmResult result;
  final VoidCallback onNew;
  final bool showNew;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final doc = [
      if (result.resultDoctype != null) result.resultDoctype!,
      if (result.resultName != null) result.resultName!,
    ].join(' ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.check_circle, color: Colors.green.shade600, size: 56),
            const SizedBox(height: 8),
            Text(l10n.assistantDoneTitle, style: theme.textTheme.titleLarge),
            if (doc.isNotEmpty) ...[
              const SizedBox(height: 8),
              SelectableText(
                doc,
                textDirection: TextDirection.ltr,
                style: theme.textTheme.titleMedium,
              ),
            ],
            if (result.message != null) ...[
              const SizedBox(height: 8),
              Text(result.message!, textAlign: TextAlign.center),
            ],
            if (result.itemResults.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final item in result.itemResults)
                ListTile(
                  key: ValueKey('item-result-${item.name}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.ok ? Icons.check_circle : Icons.error_outline,
                    color: item.ok
                        ? Colors.green.shade600
                        : theme.colorScheme.error,
                  ),
                  title: Text(item.label ?? item.name),
                  subtitle: Text(
                    item.ok
                        ? l10n.assistantApprovalItemDone
                        : [
                            l10n.assistantApprovalItemFailed,
                            if (item.message != null) item.message!,
                          ].join(' · '),
                  ),
                ),
            ],
            if (result.alreadyConfirmed) ...[
              const SizedBox(height: 8),
              Text(
                l10n.assistantAlreadyConfirmed,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (showNew) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onNew,
                icon: const Icon(Icons.add_comment_outlined),
                label: Text(l10n.assistantNewRequest),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
