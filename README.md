# Drop – Leergut-Abholung in Stuttgart

Uni-Projekt (Entrepreneurial Thinking). Drop verbindet Leute, die Pfandflaschen und Altglas loswerden wollen, mit Sammlern in der Nähe. Sammler behalten das Pfand und bekommen für Altglas eine kleine Vergütung (bar oder PayPal).

- **App:** https://app-drop.github.io/
- **Demo ohne Konto:** https://app-drop.github.io/demo.html

## Aufbau
- `index.html` – die App (HTML, CSS, JavaScript in einer Datei)
- `demo.html` – Demo-Version mit Beispieldaten, speichert nur auf dem Gerät
- `supabase/schema.sql` – Datenbank: Tabellen, Sicherheitsregeln, Abläufe (komplett, für Neueinrichtung)
- `supabase/update-2026-12-pfandanteil.sql` – Update: Pfand-Anteil in Prozent
- `supabase/update-2026-12-konto.sql` – Update: Anfragen bearbeiten, Konto löschen, eigene Fotos löschen
- `supabase/update-2026-12-feedback.sql` – Update für bestehende Datenbanken: Pfand-Modell, Beutelgrößen, Ablage-/Abholfoto, Ankunftszeit, Kurznamen
- Backend: [Supabase](https://supabase.com) (Konten, Datenbank, Foto-Speicher, Live-Updates)
- Karte: [Leaflet](https://leafletjs.com) mit Kartendaten von © OpenStreetMap-Mitwirkenden
- Adresssuche: OpenStreetMap Nominatim

## Datenschutz im Ablauf
Die genaue Adresse steht in einer eigenen Tabelle und ist nur für Abgeber und den Sammler sichtbar, der die Abholung angenommen hat. Auf der Karte erscheint für alle anderen nur ein ungefährer Punkt (± 250 m).

## Feedback-Update (Dezember 2026)
Aus den Gesprächen in Deliverable 3 umgesetzt:
1. **Pfand frei aufteilen:** Abgeber wählt, wie viel vom Pfand er zurückbekommt (0, 25, 50, 75 oder 100 %). Rechnung: Vergütung fürs Altglas minus eigener Pfand-Anteil = was unterm Strich gezahlt wird.
2. **Altglas zuerst, Beutelgrößen** S/M/L (10/20/35 Liter) mit Preisvorschlag pro Beutel.
3. **Foto vom Ablageort** (wie beim Paketdienst) und optionales **Abholfoto** des Sammlers.
4. **Geschätzte Ankunftszeit** beim Annehmen, später änderbar.
5. **Weniger persönliche Daten:** Andere sehen nur „Vorname N.“, der volle Name ist nur für einen selbst sichtbar.

## Komfort-Update (Dezember 2026)
- Passwort vergessen (Link per E-Mail) und Passwort ändern im Profil
- Konto löschen (inkl. Fotos, Anfragen, Chats; übernommene Abholungen werden wieder freigegeben)
- Offene Anfragen bearbeiten, abgelaufene mit neuer Zeit erneut einstellen, erledigte „nochmal anfragen“
- Adressvorschläge beim Tippen (Photon / OpenStreetMap)
- Seitenübergänge, Lade-Platzhalter, Ziehen zum Aktualisieren, weniger Unschärfe für flüssigeres Scrollen
