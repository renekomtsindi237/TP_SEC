import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../core/net/api.dart';
import '../domain/conversation_service.dart';
import '../core/words.dart';

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.controller, required super.child});
  final AppController controller;

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.controller;

  @override
  bool updateShouldNotify(AppScope old) => controller != old.controller;
}

/// Messages d'erreur neutres : rien qui trahisse l'usage ou aide un observateur.
String friendlyError(Object e) {
  if (e is OfflineException) return 'Connexion impossible pour le moment. Réessayez plus tard.';
  if (e is CaseGoneException) return 'Ce dossier n\'existe plus.';
  if (e is ApiException) {
    return switch (e.status) {
      404 => 'Code ou dossier introuvable.',
      429 => 'Trop de tentatives. Réessayez dans un moment.',
      403 => 'Vérification refusée. Réessayez.',
      413 => 'Le fichier est trop volumineux.',
      _ => 'Une erreur est survenue. Réessayez plus tard.',
    };
  }
  if (e is ArgumentError) return e.message?.toString() ?? 'Valeur invalide.';
  if (e is InputFormatException) return e.message;
  if (e is FormatException) return 'Le reçu saisi n\'est pas valide.';
  return 'Une erreur est survenue. Réessayez plus tard.';
}

Widget secureText(String text, {TextStyle? style}) => Text(text, style: style); // volontairement non sélectionnable
