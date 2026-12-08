import 'package:flutter/material.dart';
import 'finance_dashboard_metrics.dart';

const _dashboardGold = Color(0xFFD6AD55);
const _dashboardPanel = Color(0xFF1B1B1B);
const _dashboardMuted = Color(0xFF9B9B9B);

class FinanceDashboardSummary extends StatelessWidget {
  const FinanceDashboardSummary({
    super.key,
    required this.metrics,
    required this.formatMoney,
    required this.formatDate,
    required this.formatDigits,
  });

  final FinanceDashboardMetrics metrics;
  final String Function(num value) formatMoney;
  final String Function(DateTime value) formatDate;
  final String Function(String value) formatDigits;

  @override
  Widget build(BuildContext context) {
    final nearestTitle = metrics.nearestDueItem?['title']?.toString() ?? 'بدون سررسید باز';
    final nearestDetail = metrics.nearestDueDate == null
        ? 'سررسید باز ثبت نشده است'
        : '${formatDate(metrics.nearestDueDate!)} • ${metrics.nearestDueIsOverdue ? 'عقب‌افتاده' : 'سررسید بعدی'}';
    final largestTitle = metrics.largestCommitmentItem?['title']?.toString();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _metricCard(
                  icon: Icons.calendar_month_rounded,
                  title: 'اقساط ماه جاری',
                  value: formatMoney(metrics.currentMonthInstallmentRemaining),
                  detail: '${formatDigits(metrics.currentMonthInstallmentCount.toString())} قسط باز',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _metricCard(
                  icon: metrics.nearestDueIsOverdue ? Icons.warning_amber_rounded : Icons.event_available_rounded,
                  title: 'نزدیک‌ترین سررسید',
                  value: nearestTitle,
                  detail: nearestDetail,
                  warning: metrics.nearestDueIsOverdue,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _dashboardPanel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _dashboardGold.withOpacity(.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_balance_wallet_outlined, color: _dashboardGold, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('بزرگ‌ترین تعهد باز', style: TextStyle(color: _dashboardMuted, fontSize: 10)),
                      const SizedBox(height: 5),
                      Text(
                        largestTitle ?? 'هنوز تعهد بازی وجود ندارد',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatMoney(metrics.largestCommitmentRemaining),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _dashboardGold, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricCard({
    required IconData icon,
    required String title,
    required String value,
    required String detail,
    bool warning = false,
  }) {
    final accent = warning ? Colors.redAccent : _dashboardGold;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _dashboardPanel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withOpacity(.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 17),
              const SizedBox(width: 6),
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _dashboardMuted, fontSize: 10))),
            ],
          ),
          const SizedBox(height: 9),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: warning ? Colors.redAccent : _dashboardMuted, fontSize: 9)),
        ],
      ),
    );
  }
}
