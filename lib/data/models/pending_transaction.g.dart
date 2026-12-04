// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pending_transaction.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class PendingTransactionAdapter extends TypeAdapter<PendingTransaction> {
  @override
  final int typeId = 5;

  @override
  PendingTransaction read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return PendingTransaction(
      messageId: fields[0] as String,
      amountCents: fields[1] as int,
      currency: fields[2] as String,
      isExpense: fields[3] as bool,
      occurredAt: fields[4] as DateTime,
      merchant: fields[5] as String,
      accountLast4: fields[6] as String?,
      kind: fields[7] as String?,
      confidence: fields[8] as double,
      parseFailed: fields[9] as bool,
      failReason: fields[10] as String?,
      rawText: fields[11] as String,
      fingerprint: fields[12] as String,
      createdAt: fields[13] as DateTime,
    )..suggestedCategoryId = fields[14] as int?;
  }

  @override
  void write(BinaryWriter writer, PendingTransaction obj) {
    writer
      ..writeByte(15)
      ..writeByte(0)
      ..write(obj.messageId)
      ..writeByte(1)
      ..write(obj.amountCents)
      ..writeByte(2)
      ..write(obj.currency)
      ..writeByte(3)
      ..write(obj.isExpense)
      ..writeByte(4)
      ..write(obj.occurredAt)
      ..writeByte(5)
      ..write(obj.merchant)
      ..writeByte(6)
      ..write(obj.accountLast4)
      ..writeByte(7)
      ..write(obj.kind)
      ..writeByte(8)
      ..write(obj.confidence)
      ..writeByte(9)
      ..write(obj.parseFailed)
      ..writeByte(10)
      ..write(obj.failReason)
      ..writeByte(11)
      ..write(obj.rawText)
      ..writeByte(12)
      ..write(obj.fingerprint)
      ..writeByte(13)
      ..write(obj.createdAt)
      ..writeByte(14)
      ..write(obj.suggestedCategoryId);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PendingTransactionAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
