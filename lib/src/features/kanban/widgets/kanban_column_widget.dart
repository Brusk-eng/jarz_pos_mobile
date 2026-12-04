import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/localized_display_mappers.dart';
import '../../../core/utils/responsive_utils.dart';
import '../models/kanban_models.dart';
import 'invoice_card_widget.dart';

class KanbanColumnWidget extends StatefulWidget { // changed to Stateful for hover/drag animation
  final KanbanColumn column;
  final List<InvoiceCard> invoices;
  final Future<void> Function(String invoiceId, String fromColumnId, String newColumnId) onCardMoved;
  final bool Function(String invoiceId, String fromColumnId, String newColumnId)? canAcceptMove;
  final ValueChanged<bool>? onCardPointerActive; // new
  final Widget? headerAction;
  final Widget Function(BuildContext context, List<InvoiceCard> invoices)? customListBuilder;
  final Future<void> Function(InvoiceCard invoice, String fromColumnId)? onMobileMoveRequested;
  final bool selectionMode;
  final Set<String> selectedInvoiceIds;
  final ValueChanged<String>? onToggleInvoiceSelection;

  const KanbanColumnWidget({
    super.key,
    required this.column,
    required this.invoices,
    required this.onCardMoved,
    this.canAcceptMove,
    this.onCardPointerActive,
    this.headerAction,
    this.customListBuilder,
    this.onMobileMoveRequested,
    this.selectionMode = false,
    this.selectedInvoiceIds = const {},
    this.onToggleInvoiceSelection,
  });

  @override
  State<KanbanColumnWidget> createState() => _KanbanColumnWidgetState();
}

class _KanbanColumnWidgetState extends State<KanbanColumnWidget> {
  bool _isDragOver = false;
  String? _draggingId;
  late final ScrollController _columnScrollController;

  @override
  void initState() {
    super.initState();
    _columnScrollController = ScrollController();
  }

  @override
  void dispose() {
    _columnScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = kanbanColumnAccent(widget.column);
    final accentInk = kanbanAccentInk(accent);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutQuart,
      margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        // A soft neutral lane, faintly tinted by the state's accent, so the
        // white cards lift off it and the red/yellow delivery cues on the
        // cards stay the loudest colour on the board.
        color: Color.alphaBlend(
          accent.withValues(alpha: _isDragOver ? 0.10 : 0.04),
          const Color(0xFFF0EFF5),
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isDragOver ? accent : const Color(0xFFE3E0EA),
          width: _isDragOver ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // State accent strip: tells the columns apart at a glance.
          Container(
            height: 4,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            ),
          ),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    localizedKanbanState(context, widget.column.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2E2B3F),
                    ),
                  ),
                ),
                AnimatedScale(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutBack,
                  scale: _isDragOver ? 1.15 : 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(
                        accent.withValues(alpha: 0.16),
                        Colors.white,
                      ),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Text(
                      widget.invoices.length.toString(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: accentInk,
                      ),
                    ),
                  ),
                ),
                if (widget.headerAction != null) ...[
                  const SizedBox(width: 6),
                  widget.headerAction!,
                ],
              ],
            ),
          ),

          // Cards & drop zone
          Expanded(
            child: DragTarget<Map<String, dynamic>>(
              onWillAcceptWithDetails: (details) {
                final payload = details.data;
                final invoiceId = payload['invoiceId']?.toString() ?? '';
                final fromColumnId = payload['fromColumnId']?.toString() ?? '';
                final canAccept = widget.canAcceptMove?.call(
                      invoiceId,
                      fromColumnId,
                      widget.column.id,
                    ) ??
                    true;
                if (!canAccept) {
                  setState(() {
                    _isDragOver = false;
                  });
                  return false;
                }
                setState(() {
                  _isDragOver = true;
                });
                return true;
              },
              onLeave: (_) => setState(() { _isDragOver = false; }),
              onAcceptWithDetails: (data) async {
                setState(() { _isDragOver = false; _draggingId = null; });
                final invoiceId = data.data['invoiceId'] as String;
                final fromColumnId = data.data['fromColumnId'] as String;
                if (fromColumnId != widget.column.id) {
                  await widget.onCardMoved(invoiceId, fromColumnId, widget.column.id);
                }
              },
              builder: (context, candidateData, rejectedData) {
                final highlight = _isDragOver || candidateData.isNotEmpty;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  margin: const EdgeInsets.fromLTRB(10, 10, 10, 14),
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: highlight
                        ? Border.all(color: accent, width: 2, strokeAlign: BorderSide.strokeAlignOutside)
                        : null,
          gradient: highlight
            ? LinearGradient(
              colors: [accent.withValues(alpha: 0.08), accent.withValues(alpha: 0.02)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          )
                        : null,
                  ),
                  child: _buildList(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (widget.customListBuilder != null) {
      return widget.customListBuilder!(context, widget.invoices);
    }
    if (widget.invoices.isEmpty) return _buildEmptyState();
    return Scrollbar(
      controller: _columnScrollController,
      thumbVisibility: true,
      radius: const Radius.circular(10),
      thickness: 6,
      child: ListView.builder(
        controller: _columnScrollController,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4).copyWith(bottom: 2),
        itemCount: widget.invoices.length,
        itemBuilder: (context, index) {
          final invoice = widget.invoices[index];
          if (widget.selectionMode) {
            final isSelected = widget.selectedInvoiceIds.contains(invoice.id);
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.onToggleInvoiceSelection?.call(invoice.id),
                  child: Stack(
                    children: [
                      AbsorbPointer(
                        child: Opacity(
                          opacity: isSelected ? 0.95 : 1,
                          child: InvoiceCardWidget(invoice: invoice, isDragging: false, compact: false),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(30),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.1),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              )
                            ],
                          ),
                          child: Checkbox(
                            value: isSelected,
                            onChanged: (_) => widget.onToggleInvoiceSelection?.call(invoice.id),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          final isDraggingThis = _draggingId == invoice.id;

          final dragData = <String, dynamic>{
            'invoiceId': invoice.id,
            'fromColumnId': widget.column.id,
          };

          final feedbackWidget = Material(
            color: Colors.transparent,
            child: Transform.scale(
              scale: 1.03,
              child: Opacity(
                opacity: 0.95,
                child: SizedBox(
                  width: ResponsiveUtils.getKanbanColumnWidth(context),
                  child: InvoiceCardWidget(
                    invoice: invoice,
                    isDragging: true,
                    compact: true,
                  ),
                ),
              ),
            ),
          );

          final childWhenDraggingWidget = AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: 0.25,
            child: InvoiceCardWidget(invoice: invoice, isDragging: false, compact: false),
          );

          final cardChild = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => widget.onCardPointerActive?.call(true),
            onTapUp: (_) => widget.onCardPointerActive?.call(false),
            onTapCancel: () => widget.onCardPointerActive?.call(false),
            child: _buildCardWithMobileAction(invoice, isDraggingThis),
          );

          // On web use Draggable (click-and-drag); on mobile use
          // LongPressDraggable so scrolling isn't hijacked.
          final draggable = kIsWeb
              ? Draggable<Map<String, dynamic>>(
                  data: dragData,
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  maxSimultaneousDrags: 1,
                  onDragStarted: () => setState(() => _draggingId = invoice.id),
                  onDraggableCanceled: (velocity, offset) {
                    setState(() => _draggingId = null);
                    widget.onCardPointerActive?.call(false);
                  },
                  onDragEnd: (_) {
                    setState(() => _draggingId = null);
                    widget.onCardPointerActive?.call(false);
                  },
                  feedback: feedbackWidget,
                  childWhenDragging: childWhenDraggingWidget,
                  child: cardChild,
                )
              : LongPressDraggable<Map<String, dynamic>>(
                  data: dragData,
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  maxSimultaneousDrags: 1,
                  onDragStarted: () => setState(() => _draggingId = invoice.id),
                  onDraggableCanceled: (velocity, offset) {
                    setState(() => _draggingId = null);
                    widget.onCardPointerActive?.call(false);
                  },
                  onDragEnd: (_) {
                    setState(() => _draggingId = null);
                    widget.onCardPointerActive?.call(false);
                  },
                  feedback: feedbackWidget,
                  childWhenDragging: childWhenDraggingWidget,
                  child: cardChild,
                );

          return Listener(
            onPointerDown: (_) => widget.onCardPointerActive?.call(true),
            onPointerUp: (_) => widget.onCardPointerActive?.call(false),
            onPointerCancel: (_) => widget.onCardPointerActive?.call(false),
            child: draggable,
          );
        },
      ),
    );
  }

  Widget _buildCardWithMobileAction(InvoiceCard invoice, bool isDraggingThis) {
    final card = AnimatedScale(
      duration: const Duration(milliseconds: 160),
      scale: isDraggingThis ? 0.92 : 1,
      child: InvoiceCardWidget(
        invoice: invoice,
        isDragging: false,
        compact: false,
      ),
    );

    if (!ResponsiveUtils.isPhone(context) || widget.onMobileMoveRequested == null) {
      return card;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 4, bottom: 8),
            child: OutlinedButton.icon(
              onPressed: () => widget.onMobileMoveRequested?.call(invoice, widget.column.id),
              icon: const Icon(Icons.drive_file_move, size: 16),
              label: Text(context.l10n.kanbanMoveAction),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 250),
        opacity: _isDragOver ? 0.2 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.inbox_outlined, size: 46, color: Colors.grey[400]),
              const SizedBox(height: 10),
              Text(
                context.l10n.kanbanNoInvoices,
                style: TextStyle(color: Colors.grey[600], fontSize: 13),
              ),
              const SizedBox(height: 6),
              Text(
                'Long press & drag here',
                style: TextStyle(color: Colors.grey[500], fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

/// The accent colour for a Kanban column, chosen on the client by state.
///
/// The server's column colours never matched the live state names (see
/// `kanban.py`), so every production column arrived as the same #F5F5F5 grey.
/// Red and amber are deliberately not used: they belong to the late /
/// due-soon delivery cues on the cards.
Color kanbanColumnAccent(KanbanColumn column) {
  final key = '${column.id} ${column.name}'.toLowerCase();
  if (key.contains('return')) return const Color(0xFFD9488F); // berry pink
  if (key.contains('cancel')) return const Color(0xFF94A3B8); // slate
  if (key.contains('out for') || key.contains('out_for')) {
    return const Color(0xFF0D9488); // teal
  }
  if (key.contains('deliver') || key.contains('complet')) {
    return const Color(0xFF16A34A); // green
  }
  if (key.contains('ready')) return const Color(0xFF0284C7); // sky
  if (key.contains('progress') ||
      key.contains('prepar') ||
      key.contains('process')) {
    return const Color(0xFF7C3AED); // violet
  }
  if (key.contains('recie') || key.contains('recei')) {
    return const Color(0xFF2563EB); // blue
  }
  return const Color(0xFF6E6B80); // muted plum
}

/// A dark shade of [accent] for text on a light tint of it (the count pill).
/// Lightness 0.20 keeps every accent at 6.3:1 or more on its 16% tint (teal is
/// the weakest; 0.28 left teal and green under AA).
Color kanbanAccentInk(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  return hsl.withLightness(0.20).toColor();
}
