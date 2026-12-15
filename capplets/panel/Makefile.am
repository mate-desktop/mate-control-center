# This is used in MATECC_CAPPLETS_CFLAGS
cappletname = panel

bin_PROGRAMS = mate-panel-properties

BUILT_SOURCES = mate-panel-properties-resources.c
nodist_mate_panel_properties_SOURCES = $(BUILT_SOURCES)
mate_panel_properties_SOURCES = \
	capplet-util.vapi \
	mate-panel-properties.vala \
	pp-config.vala \
	pp-monitors.vala \
	pp-panel.vala \
	pp-window.vala

AM_VALAFLAGS = \
	--target-glib=2.64 \
	--pkg gtk+-3.0 \
	--pkg gio-unix-2.0 \
	--gresourcesdir=$(srcdir) \
	--gresources=$(srcdir)/org.mate.mcc.panel.gresource.xml

mate_panel_properties_LDADD = $(MATECC_CAPPLETS_LIBS)

mate-panel-properties-resources.c: org.mate.mcc.panel.gresource.xml Makefile $(shell $(GLIB_COMPILE_RESOURCES) --generate-dependencies --sourcedir $(srcdir) $(srcdir)/org.mate.mcc.panel.gresource.xml)
	$(AM_V_GEN) XMLLINT=$(XMLLINT) $(GLIB_COMPILE_RESOURCES) --target $@ --sourcedir $(srcdir) --generate --c-name panel_properties $<

desktopdir = $(datadir)/applications
Desktop_in_files = mate-panel-properties.desktop.in
desktop_DATA = $(Desktop_in_files:.desktop.in=.desktop)

$(desktop_DATA): $(Desktop_in_files)
if USE_NLS
	$(AM_V_GEN) $(MSGFMT) --desktop --keyword= --keyword=Name --keyword=Comment --keyword=Keywords --template $< -d $(top_srcdir)/po -o $@
else
	$(AM_V_GEN) sed '/^# Translators/d' < $< > $@
endif

# valac output is not warning-clean (unused temporaries), so no WARN_CFLAGS here.
AM_CPPFLAGS =				\
	-include config.h		\
	$(MATECC_CAPPLETS_CFLAGS)

AM_CFLAGS = -w

CLEANFILES = $(BUILT_SOURCES) $(MATECC_CAPPLETS_CLEANFILES) $(desktop_DATA)
EXTRA_DIST = $(Desktop_in_files) org.mate.mcc.panel.gresource.xml pp-window.ui

-include $(top_srcdir)/git.mk
