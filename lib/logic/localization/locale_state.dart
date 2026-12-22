import 'package:equatable/equatable.dart';
import 'package:material_ui/material_ui.dart';

class LocaleState extends Equatable {
  final Locale locale;
  const LocaleState({this.locale = const Locale('en')});

  LocaleState copyWith({Locale? locale}) => LocaleState(locale: locale ?? this.locale);

  @override
  List<Object?> get props => [locale];
}
