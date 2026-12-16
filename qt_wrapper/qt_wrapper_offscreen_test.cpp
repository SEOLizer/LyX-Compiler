// qt_wrapper/qt_wrapper_offscreen_test.cpp — Wirkungstest der Qt-Huelle (#3350).
//
// Ruft die exportierten _qt_*-Funktionen gegen libqtlyx.so auf und prueft das
// ERGEBNIS, nicht den Rueckgabewert allein: Zelle gesetzt -> Zelle gelesen,
// Farbdialog -> die vom Dialog gewaehlte Farbe, Dateidialog -> der Filter
// steht im Dialog. Die Dialoge laufen offscreen; ein Zeitgeber findet das
// modale Fenster (QApplication::activeModalWidget) und bedient es programmatisch.
//
// Aufruf: QT_QPA_PLATFORM=offscreen ./qt_wrapper_offscreen_test
// Ausgabe je Pruefung PASS/FAIL, Exit 1 bei einem FAIL.
#include <QApplication>
#include <QColorDialog>
#include <QFileDialog>
#include <QFontDialog>
#include <QPlainTextEdit>
#include <QStandardItemModel>
#include <QTableView>
#include <QTreeView>
#include <QTimer>
#include <cstdio>
#include <cstdlib>
#include <cstring>

extern "C" {
long long _qt_init(void);
long long _qt_tablewidget_create(long long parent, long long rows, long long cols);
long long _qt_tablewidget_set_row_count(long long tw, long long rows);
long long _qt_tablewidget_set_column_count(long long tw, long long cols);
long long _qt_tablewidget_set_item(long long tw, long long row, long long col, long long text);
long long _qt_tablewidget_get_item(long long tw, long long row, long long col);
long long _qt_tablewidget_clear(long long tw);
long long _qt_treewidget_create(long long parent);
long long _qt_treewidget_add_item(long long tw, long long text);
long long _qt_textedit_create(long long parent, long long text);
long long _qt_textedit_set_placeholder(long long te, long long text);
long long _qt_color_dialog(long long parent, long long initial);
long long _qt_font_dialog(long long parent, long long family, long long size);
long long _qt_file_open_dialog(long long parent, long long title, long long filter);
long long QStringToUtf8(long long qs);
void QStringFree(long long qs);
}

static int pass = 0, fail = 0;
static void check(bool ok, const char* name) {
    std::printf("%s %s\n", ok ? "PASS" : "FAIL", name);
    ok ? ++pass : ++fail;
}

// Text einer Zelle ueber den Lyx-Weg (Griff -> C-Text -> Griff freigeben)
static QString cell(long long tw, long long r, long long c, bool* present) {
    long long h = _qt_tablewidget_get_item(tw, r, c);
    *present = h != 0;
    if (!h) return QString();
    char* u = (char*)QStringToUtf8(h);
    QString s = QString::fromUtf8(u);
    std::free(u);
    QStringFree(h);
    return s;
}

// Zeitgeber-Helfer: bedient das gerade offene modale Fenster.
static QWidget* modal() { return QApplication::activeModalWidget(); }

static void pick_color() {
    auto* d = qobject_cast<QColorDialog*>(modal());
    if (!d) return;
    d->setCurrentColor(QColor(10, 20, 30, 255));
    d->accept();
}
static void pick_font() {
    auto* d = qobject_cast<QFontDialog*>(modal());
    if (!d) return;
    d->setCurrentFont(QFont("DejaVu Sans", 14));
    d->accept();
}
static QStringList g_filters_seen;
static void pick_file() {
    auto* d = qobject_cast<QFileDialog*>(modal());
    if (!d) return;
    g_filters_seen = d->nameFilters();
    static_cast<QDialog*>(d)->done(QDialog::Accepted);
}

int main() {
    if (!_qt_init()) { std::printf("FAIL Qt nicht verfuegbar\n"); return 1; }

    // 1) Tabelle: Groesse, Zelle setzen, lesen, Bereich, leere Zelle
    long long tw = _qt_tablewidget_create(0, 0, 0);
    check(_qt_tablewidget_set_row_count(tw, 3) == 0 && _qt_tablewidget_set_column_count(tw, 2) == 0,
          "tablewidget: Zeilen/Spalten setzen");
    check(_qt_tablewidget_set_item(tw, 1, 1, (long long)"Mitte") == 0, "tablewidget: set_item (1,1) meldet 0");
    bool present = false;
    QString got = cell(tw, 1, 1, &present);
    check(present && got == "Mitte", "tablewidget: get_item(1,1) liefert den gesetzten Text");
    cell(tw, 0, 0, &present);
    check(!present, "tablewidget: leere Zelle (0,0) liefert keinen Text, nicht den Vorgaenger");
    check(_qt_tablewidget_set_item(tw, 5, 0, (long long)"x") == -1, "tablewidget: set_item ausserhalb -> -1");
    check(_qt_tablewidget_set_item(tw, 0, 0, (long long)"Erste") == 0 && cell(tw, 0, 0, &present) == "Erste",
          "tablewidget: zweite Zelle unabhaengig von (1,1)");
    check(cell(tw, 1, 1, &present) == "Mitte", "tablewidget: Schreiben auf (0,0) aendert (1,1) nicht");
    _qt_tablewidget_clear(tw);
    cell(tw, 1, 1, &present);
    check(!present, "tablewidget: clear entfernt den Inhalt");

    // Erstbefuellung ueber create-Argumente
    long long tw2 = _qt_tablewidget_create(0, 4, 5);
    auto* m2 = qobject_cast<QStandardItemModel*>(static_cast<QTableView*>((void*)tw2)->model());
    check(m2 && m2->rowCount() == 4 && m2->columnCount() == 5, "tablewidget: create(rows,cols) legt die Groesse an");

    // 2) Baumansicht: Eintrag wird Zeile im Modell, nicht der Fenstertitel
    long long tr = _qt_treewidget_create(0);
    _qt_treewidget_add_item(tr, (long long)"Wurzel");
    auto* mt = qobject_cast<QStandardItemModel*>(static_cast<QTreeView*>((void*)tr)->model());
    check(mt && mt->rowCount() == 1 && mt->item(0)->text() == "Wurzel" &&
          static_cast<QTreeView*>((void*)tr)->windowTitle().isEmpty(),
          "treewidget: add_item legt einen Eintrag an (kein Fenstertitel)");

    // 3) Platzhalter am Textfeld
    long long te = _qt_textedit_create(0, 0);
    _qt_textedit_set_placeholder(te, (long long)"Suchbegriff");
    check(QString(static_cast<QPlainTextEdit*>((void*)te)->placeholderText()) == "Suchbegriff",
          "textedit: Platzhalter wird gesetzt");

    // 4) Farbdialog: der gewaehlte Wert kommt zurueck (0xAABBGGRR)
    QTimer::singleShot(50, pick_color);
    long long col = _qt_color_dialog(0, 0xFF000000LL);
    check(col == 0xFF1E140ALL, "color_dialog: liefert die gewaehlte Farbe 0xFF1E140A (nicht den Anfangswert)");

    // 5) Schriftdialog: Familie und Groesse werden zurueckgeschrieben
    char fam[256] = "Sans";
    long long size = 9;
    QTimer::singleShot(50, pick_font);
    long long ok = _qt_font_dialog(0, (long long)fam, (long long)&size);
    check(ok == 1 && size == 14, "font_dialog: uebernommen, Punktgroesse 14 zurueckgeschrieben");

    // 6) Dateidialog: der Filter geht in den Dialog
    QTimer::singleShot(50, pick_file);
    long long h = _qt_file_open_dialog(0, (long long)"Oeffnen", (long long)"Lyx (*.lyx);;Alle (*)");
    check(g_filters_seen.size() == 2 && g_filters_seen[0] == "Lyx (*.lyx)",
          "file_open_dialog: Filter erreicht den Dialog (nameFilters)");
    if (h) QStringFree(h);

    std::printf("--- %d PASS, %d FAIL\n", pass, fail);
    return fail == 0 ? 0 : 1;
}
