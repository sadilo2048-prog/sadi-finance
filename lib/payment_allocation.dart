class PaymentAllocation {
 final String itemId,title,due;final int amount,paidBefore,paidAfter,remainingBefore,deducted;
 const PaymentAllocation({required this.itemId,required this.title,required this.due,required this.amount,required this.paidBefore,required this.paidAfter,required this.remainingBefore,required this.deducted});
 Map<String,dynamic> toJson()=>{'item_id':itemId,'title':title,'due':due,'installment_amount':amount,'paid_before':paidBefore,'paid_after':paidAfter,'remaining_before':remainingBefore,'amount':deducted};
}
class PaymentAllocationTarget {final String id,title;final DateTime due;final int amount,paid;const PaymentAllocationTarget({required this.id,required this.title,required this.due,required this.amount,required this.paid});}
class PaymentAllocationResult {final List<PaymentAllocation> allocations;final int unallocatedAmount;const PaymentAllocationResult({required this.allocations,required this.unallocatedAmount});}
PaymentAllocationResult allocateExcessPayment(int excess,List<PaymentAllocationTarget> targets){
 if(excess<0)throw ArgumentError.value(excess,'excess','Must not be negative');
 final ordered=List<PaymentAllocationTarget>.from(targets)..sort((a,b)=>a.due.compareTo(b.due));
 var remaining=excess;final allocations=<PaymentAllocation>[];
 for(final target in ordered){if(remaining<=0)break;final left=(target.amount-target.paid).clamp(0,1<<60).toInt();if(left<=0)continue;final deducted=remaining<left?remaining:left;allocations.add(PaymentAllocation(itemId:target.id,title:target.title,due:target.due.toIso8601String(),amount:target.amount,paidBefore:target.paid,paidAfter:target.paid+deducted,remainingBefore:left,deducted:deducted));remaining-=deducted;}
 return PaymentAllocationResult(allocations:List.unmodifiable(allocations),unallocatedAmount:remaining);
}