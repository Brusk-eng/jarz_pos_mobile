import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/user_error_message.dart';
import '../../../core/widgets/app_drawer.dart';
import '../data/assistant_models.dart';
import '../state/assistant_notifier.dart';
import 'assistant_history_screen.dart';
import 'widgets/approval_draft_card.dart';
import 'widgets/assistant_answer_view.dart';
import 'widgets/assistant_briefing_card.dart';
import 'widgets/assistant_card_parts.dart';
import 'widgets/assistant_composer.dart';
import 'widgets/assistant_follow_up_widgets.dart';
import 'widgets/assistant_kind_ui.dart';
import 'widgets/assistant_turn_views.dart';
import 'widgets/cash_transfer_draft_card.dart';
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
import 'widgets/task_update_draft_card.dart';
import 'widgets/undo_draft_card.dart';

/// Staff Assistant: a conversation. A voice note, typed text and photos go
/// out as ONE message and become a draft the user edits and confirms. Nothing
/// is posted until Confirm.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key, this.requestId});

  /// `/assistant?request=AST-…` (the WhatsApp link): the request to open.
  final String? requestId;

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ImagePicker _picker = ImagePicker();
  AssistantNotifier? _boundNotifier;

  @override
  void initState() {
    super.initState();
    // A recording that stops at the time limit sends the typed text too.
    _boundNotifier = _notifier..typedTextSource = () => _text.text;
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
    _boundNotifier?.typedTextSource = null;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  AssistantNotifier get _notifier =>
      ref.read(assistantNotifierProvider.notifier);

  String _typedText() => _text.text.trim();

  Future<void> _sendText() async {
    final text = _typedText();
    final tray = ref.read(assistantNotifierProvider).attachments;
    if (text.isEmpty && tray.isEmpty) {
      _notifier.sendText('');
      return;
    }
    FocusScope.of(context).unfocus();
    // The field and the tray empty only once the message is delivered.
    await _notifier.sendText(text);
  }

  /// Mic: starts a recording; stopping sends the voice note together with the
  /// typed text and the tray's photos.
  Future<void> _toggleMic(AssistantState state) async {
    if (state.phase == AssistantPhase.recording) {
      final text = _typedText();
      await _notifier.stopRecordingAndSend(text: text.isEmpty ? null : text);
    } else {
      FocusScope.of(context).unfocus();
      await _notifier.startRecording();
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Photos go into the tray; nothing is sent until the user sends.
  Future<void> _pickImages(ImageSource source) async {
    final room =
        kAssistantMaxPhotos -
        ref.read(assistantNotifierProvider).attachments.length;
    if (room <= 0) {
      _toast(context.l10n.assistantPhotosMax);
      return;
    }
    final files = <XFile>[];
    try {
      if (source == ImageSource.gallery) {
        files.addAll(
          await _picker.pickMultiImage(
            maxWidth: 2000,
            imageQuality: 80,
            limit: room < 2 ? null : room,
          ),
        );
      } else {
        final file = await _picker.pickImage(
          source: source,
          maxWidth: 2000,
          imageQuality: 80,
        );
        if (file != null) files.add(file);
      }
    } catch (e) {
      if (!mounted) return;
      _toast(context.userErrorMessage(e));
      return;
    }
    if (files.isEmpty || !mounted) return;
    final photos = <AssistantPhoto>[];
    for (final file in files) {
      photos.add(
        AssistantPhoto(bytes: await file.readAsBytes(), mime: _imageMime(file)),
      );
    }
    if (!mounted) return;
    if (!_notifier.addPhotos(photos) &&
        ref.read(assistantNotifierProvider).attachments.length >=
            kAssistantMaxPhotos) {
      _toast(context.l10n.assistantPhotosMax);
    }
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

  String _kindLabel(String kind) => assistantKindLabel(context.l10n, kind);

  Future<void> _openHistory() async {
    final thread = await context.push<String>(assistantHistoryRoute);
    if (thread == null || thread.isEmpty || !mounted) return;
    await _notifier.openThread(thread);
  }

  Future<void> _pickMode(AssistantState state, AssistantBootstrap boot) async {
    final choice = await showAssistantModeSheet(
      context,
      allowedKinds: boot.allowedKinds,
      selectedKind: state.selectedKind,
      briefingEnabled: state.acceptsInput && !state.briefingLoading,
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case AssistantModeAuto():
        _notifier.selectKind(null);
      case AssistantModeBriefing():
        _notifier.loadBriefing();
      case AssistantModeKind(:final kind):
        _notifier.selectKind(kind);
    }
  }

  int _scrollSignature(AssistantState s) => Object.hash(
    s.pastTurns.length,
    s.cards.length,
    s.phase,
    s.briefing != null,
    s.liveText,
    s.threadLoading,
    s.cards.map((c) => c.status).join(','),
  );

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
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
      if (next.sentSerial != (prev?.sentSerial ?? 0)) _text.clear();
      if (prev == null || _scrollSignature(prev) != _scrollSignature(next)) {
        _scrollToEnd();
      }
    });

    final hasConversation =
        !state.isEmptyConversation || state.threadId != null;
    final locked = state.isBusy || state.phase == AssistantPhase.recording;
    // Opening another conversation would drop a draft that is still open.
    final historyLocked =
        locked || state.phase == AssistantPhase.draft || state.threadLoading;
    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(
        title: Text(l10n.assistantTitle),
        actions: [
          IconButton(
            key: const ValueKey('assistant-history'),
            tooltip: l10n.assistantHistoryTooltip,
            icon: const Icon(Icons.history),
            onPressed: historyLocked ? null : _openHistory,
          ),
          if (hasConversation)
            IconButton(
              key: const ValueKey('assistant-new'),
              tooltip: l10n.assistantNewConversation,
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: locked ? null : _notifier.newConversation,
            ),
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

    // A card's own voice reply/edit has its mic on the card; the composer
    // (and its text) stays out of that correction.
    final showInput =
        state.acceptsInput ||
        (state.phase == AssistantPhase.recording &&
            state.followUpIndex == null);
    final live = _buildLive(context, state, boot);
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            children: [
              if (state.isEmptyConversation)
                _EmptyState(
                  allowedKinds: boot.allowedKinds,
                  briefingLoading: state.briefingLoading,
                  onBriefing: state.acceptsInput
                      ? _notifier.loadBriefing
                      : null,
                  onExample: (text) {
                    _text.text = text;
                    _text.selection = TextSelection.collapsed(
                      offset: text.length,
                    );
                  },
                ),
              if (state.threadLoading)
                _BusyCard(text: l10n.assistantConversationLoading),
              for (var i = 0; i < state.pastTurns.length; i++) ...[
                if (state.pastTurns[i].showUser)
                  AssistantUserBubble(
                    text: state.pastTurns[i].userText,
                    transcript: state.pastTurns[i].transcript,
                    voice: state.pastTurns[i].voice,
                    images: state.pastTurns[i].images,
                    imageCount: state.pastTurns[i].imageCount,
                  ),
                AssistantPastTurnView(
                  turn: state.pastTurns[i],
                  onReopen: state.acceptsInput
                      ? () => _notifier.reopenTurn(i)
                      : null,
                ),
              ],
              ...live,
            ],
          ),
        ),
        if (showInput)
          AssistantComposer(
            state: state,
            controller: _text,
            modeLabel: state.selectedKind == null
                ? l10n.assistantKindAuto
                : _kindLabel(state.selectedKind!),
            onModeTap: () => _pickMode(state, boot),
            onSend: _sendText,
            onMic: () => _toggleMic(state),
            onCancelRecording: _notifier.cancelRecording,
            onCamera: () => _pickImages(ImageSource.camera),
            onGallery: () => _pickImages(ImageSource.gallery),
            onRemovePhoto: _notifier.removePhoto,
          ),
      ],
    );
  }

  /// The live exchange: the user's bubble, the briefing, the busy card and
  /// the fully interactive cards.
  List<Widget> _buildLive(
    BuildContext context,
    AssistantState state,
    AssistantBootstrap boot,
  ) {
    final l10n = context.l10n;
    final transcript = state.result?.transcript;
    final typed = state.liveText;
    final sending = state.phase == AssistantPhase.sending;
    final bubble = AssistantUserBubble(
      text: typed,
      transcript: transcript,
      voice: sending && state.lastInputWasVoice && transcript == null,
      images: state.liveImages,
      imageCount: state.liveImages.isEmpty
          ? (state.result?.imageCount ?? 0)
          : 0,
    );
    return [
      if (bubble.hasContent && (state.cards.isNotEmpty || sending)) bubble,
      if (state.briefing != null)
        AssistantBriefingCard(
          briefing: state.briefing!,
          onClose: _notifier.closeBriefing,
        ),
      if (sending && !state.threadLoading)
        _BusyCard(text: l10n.assistantSending),
      for (var i = 0; i < state.cards.length; i++)
        ..._buildCard(context, state, boot, i),
    ];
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
          card.result.isFailed && !card.result.hasDraft
              ? AssistantFailedLine(result: card.result)
              : AssistantAnswerView(result: card.result),
        AssistantCardStatus.confirmed => AssistantDoneTile(
          result: card.confirmResult!,
          onNew: _notifier.newConversation,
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
        posProfiles: boot.posProfiles,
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
        countWarehouses: boot.countWarehouses,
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
        branches: [for (final p in boot.posProfiles) p.name],
        onChanged: update,
      ),
      TaskUpdateDraft d => TaskUpdateDraftCard(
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
      CashTransferDraft d => CashTransferDraftCard(
        draft: d,
        enabled: enabled,
        accounts: boot.cashAccounts,
        onChanged: update,
      ),
    };
    // A failed production request that carries a shortage plan offers the fix.
    final failed =
        cardState.confirmError != null ||
        cardState.result.status?.toLowerCase() == 'failed';
    final fixRetry =
        failed &&
        draft is ProductionDraft &&
        (draft.shortageFix?.hasItems ?? false);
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
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: kAssistantWarnColor),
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
                        : () {
                            if (fixRetry) {
                              // "Fix and try again" turns the fix on first.
                              final d = draft;
                              _notifier.updateDraft(
                                d.copyWith(
                                  shortageFix: d.shortageFix!.copyWith(
                                    enabled: true,
                                  ),
                                ),
                                index: index,
                              );
                            }
                            _notifier.confirm(index: index);
                          },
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
                          : (fixRetry
                                ? l10n.assistantFixAndRetry
                                : cardState.confirmError != null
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
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.allowedKinds,
    required this.briefingLoading,
    required this.onBriefing,
    required this.onExample,
  });

  final List<String> allowedKinds;
  final bool briefingLoading;
  final VoidCallback? onBriefing;
  final void Function(String text) onExample;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final examples = <(String, String)>[
      if (allowedKinds.contains(AssistantKind.production))
        (AssistantKind.production, l10n.assistantExampleProduction),
      if (allowedKinds.contains(AssistantKind.expense))
        (AssistantKind.expense, l10n.assistantExampleExpense),
      if (allowedKinds.contains(AssistantKind.purchaseInvoice))
        (AssistantKind.purchaseInvoice, l10n.assistantExamplePurchase),
      if (allowedKinds.contains(AssistantKind.task))
        (AssistantKind.task, l10n.assistantExampleTask),
      if (allowedKinds.contains(AssistantKind.ask))
        (AssistantKind.ask, l10n.assistantExampleAsk),
    ].take(4).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.auto_awesome, size: 36, color: theme.colorScheme.primary),
          const SizedBox(height: 10),
          Text(
            l10n.assistantGreeting,
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            l10n.assistantIntro,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            key: const ValueKey('assistant-briefing'),
            onPressed: onBriefing == null || briefingLoading
                ? null
                : onBriefing,
            icon: briefingLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wb_sunny_outlined, size: 18),
            label: Text(l10n.assistantBriefingChip),
          ),
          if (examples.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              l10n.assistantTryAsking,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (kind, text) in examples)
                  ActionChip(
                    key: ValueKey('example-$kind'),
                    avatar: Icon(assistantKindIcon(kind), size: 16),
                    label: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width - 120,
                      ),
                      child: Text(text, overflow: TextOverflow.ellipsis),
                    ),
                    onPressed: () => onExample(text),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BusyCard extends StatelessWidget {
  const _BusyCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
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
            child: Text(text, style: TextStyle(color: scheme.onErrorContainer)),
          ),
        ],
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
