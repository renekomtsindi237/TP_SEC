// Squelette de tests négatifs à brancher sur l'implémentation CryptoFacade
// Cas obligatoires :
// 1. Message modifié (1 octet altéré dans ciphertext ou AAD) -> rejet
// 2. Message rejoué / réordonné (même enveloppe avec seq différent) -> rejet
// 3. Fichier tronqué (dernier bloc retiré) -> rejet
// 4. Mauvaise clé (clé d'un autre dossier ou référent) -> rejet
void main() {
  // À compléter dès que l'adaptateur libsodium (ou le repli documenté) est branché.
}
