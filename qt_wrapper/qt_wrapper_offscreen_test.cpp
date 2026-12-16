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
#include <QAction>
#include <QMainWindow>
#include <QMenu>
#include <QMenuBar>
#include <QToolBar>
#include <QColorDialog>
#include <QFileDialog>
#include <QFontDialog>
#include <QPlainTextEdit>
#include <QStandardItemModel>
#include <QTableView>
#include <QTreeView>
#include <QTimer>
#include <QMessageBox>
#include <QInputDialog>
#include <QElapsedTimer>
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
long long _qt_create_window(long long title, long long width, long long height);
long long _qt_menubar_create(long long w);
long long _qt_menu_create(long long t);
long long _qt_menu_add_menu(long long m, long long sub);
long long _qt_action_create(long long t, long long cb);
long long _qt_action_was_triggered(long long a);
long long _qt_menu_add_action(long long m, long long a);
long long _qt_toolbar_create(long long w, long long t);
long long _qt_toolbar_add_action(long long tb, long long a);
long long _qt_timer_create(long long ms);
long long _qt_timer_start(long long t);
long long _qt_timer_stop(long long t);
long long _qt_timer_delete(long long t);
long long _qt_timer_on_timeout(long long t, long long cb);
long long _qt_timer_was_fired(long long t);
long long _qt_msgbox_show(long long t, long long x, long long ty);
long long _qt_input_dialog(long long p, long long t, long long l, long long d);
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
static QString g_msg_title, g_msg_text; static int g_msg_icon = -1;
static void pick_msgbox() {
    auto* d = qobject_cast<QMessageBox*>(modal());
    if (!d) return;
    g_msg_title = d->windowTitle(); g_msg_text = d->text(); g_msg_icon = (int)d->icon();
    d->accept();
}
static QString g_in_label; static QString g_in_default;
static void pick_input() {
    auto* d = qobject_cast<QInputDialog*>(modal());
    if (!d) return;
    g_in_label = d->labelText(); g_in_default = d->textValue();
    d->setTextValue("neu");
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

    // 6b) #3367: Meldungsfenster und Eingabedialog (blockierten, daher nicht gemessen)
    QTimer::singleShot(50, pick_msgbox);
    check(_qt_msgbox_show((long long)"Titel", (long long)"Text", 2) == 0
          && g_msg_title == "Titel" && g_msg_text == "Text" && g_msg_icon == (int)QMessageBox::Critical,
          "msgbox_show: Titel, Text und Symbol (Typ 2 = Critical) stehen im Dialog");
    QTimer::singleShot(50, pick_input);
    long long ih = _qt_input_dialog(0, (long long)"Eingabe", (long long)"Name:", (long long)"vorgabe");
    check(g_in_label == "Name:" && g_in_default == "vorgabe" && ih != 0 && QStringToUtf8(ih) != 0,
          "input_dialog: Beschriftung und Vorgabe im Dialog, Rueckgabe vorhanden");
    if (ih) { long long u = QStringToUtf8(ih); check(u && std::strcmp((char*)u, "neu") == 0, "input_dialog: liefert den eingegebenen Text 'neu'"); QStringFree(ih); }

    // 7) Menue, Aktion, Werkzeugleiste: echte Qt-Objekte am Fenster
    long long win = _qt_create_window((long long)"Menue", 400, 300);
    long long mb = _qt_menubar_create(win);
    auto* qwin = static_cast<QMainWindow*>((void*)win);
    check(mb != 0 && qwin->menuBar() == static_cast<QMenuBar*>((void*)mb),
          "menubar: am Fenster gesetzt (menuBar() zeigt auf den Rueckgabegriff)");
    long long mnu = _qt_menu_create((long long)"Datei");
    check(_qt_menu_add_menu(mb, mnu) == 0 && qwin->menuBar()->actions().size() == 1
          && qwin->menuBar()->actions()[0]->text() == "Datei",
          "menu: in die Menueleiste gehaengt, Titel 'Datei' sichtbar");
    long long act = _qt_action_create((long long)"Beenden", 7);
    check(static_cast<QAction*>((void*)act)->text() == "Beenden", "action: Text 'Beenden' gesetzt");
    check(_qt_menu_add_action(mnu, act) == 0 && static_cast<QMenu*>((void*)mnu)->actions().size() == 1
          && static_cast<QMenu*>((void*)mnu)->actions()[0] == static_cast<QAction*>((void*)act),
          "menu: Aktion im Menue enthalten (genau eine)");
    static_cast<QAction*>((void*)act)->trigger();
    check(_qt_action_was_triggered(act) == 1 && _qt_action_was_triggered(act) == 0,
          "action: trigger() wird einmal gemeldet und dann zurueckgesetzt");
    check(_qt_menu_add_action(0, act) == -1 && _qt_toolbar_create(0, (long long)"x") == 0,
          "menu/toolbar: fehlender Empfaenger -> -1 bzw. 0, kein Absturz");
    long long tb = _qt_toolbar_create(win, (long long)"Werkzeug");
    check(tb != 0 && qwin->findChildren<QToolBar*>().contains(static_cast<QToolBar*>((void*)tb))
          && static_cast<QToolBar*>((void*)tb)->windowTitle() == "Werkzeug",
          "toolbar: am Fenster angelegt, Titel 'Werkzeug'");
    check(_qt_toolbar_add_action(tb, act) == 0 && static_cast<QToolBar*>((void*)tb)->actions().contains(static_cast<QAction*>((void*)act)),
          "toolbar: Aktion in der Werkzeugleiste enthalten");

    // 8) #3367: Timer-Timeout als Ereignismarker. Vorher wurde der Parameter als
    // std::function gelesen; der erste Timeout lief ins Leere (Absturz).
    long long tm = _qt_timer_create(5);
    check(_qt_timer_on_timeout(tm, 42) == 0 && _qt_timer_on_timeout(tm, 43) == 0,
          "timer: on_timeout nimmt eine Kennung an (auch zweimal)");
    check(_qt_timer_was_fired(tm) == 0, "timer: vor dem Start kein Timeout gemeldet");
    _qt_timer_start(tm);
    { QElapsedTimer el; el.start(); while (el.elapsed() < 150) QCoreApplication::processEvents(QEventLoop::AllEvents, 10); }
    _qt_timer_stop(tm);
    long long fired = _qt_timer_was_fired(tm);
    check(fired >= 5 && fired <= 40, "timer: bei 5 ms in 150 ms zwischen 5 und 40 Timeouts gezaehlt (doppelt verbunden ergaebe das Doppelte)");
    check(_qt_timer_was_fired(tm) == 0, "timer: was_fired setzt den Zaehler zurueck");
    check(_qt_timer_on_timeout(0, 1) == -1 && _qt_timer_was_fired(0) == 0, "timer: Nullgriff -> -1 bzw. 0");
    _qt_timer_delete(tm);

    std::printf("--- %d PASS, %d FAIL\n", pass, fail);
    return fail == 0 ? 0 : 1;
}
