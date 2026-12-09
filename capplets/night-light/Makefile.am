bin_PROGRAMS = mate-night-light-properties

BUILT_SOURCES = mate-night-light-properties-resources.c
nodist_mate_night_light_properties_SOURCES = $(BUILT_SOURCES)
mate_night_light_properties_SOURCES = mate-night-light-properties.vala

mate_night_light_properties_VALAFLAGS = --pkg gtk+-3.0 --pkg gio-2.0 --pkg posix

mate_night_light_properties_CPPFLAGS = \
	-include $(top_builddir)/config.h			\
	-DMATELOCALEDIR=\""$(datadir)/locale"\"		\
	$(CAPPLET_CFLAGS)

mate_night_light_properties_LDADD = $(CAPPLET_LIBS) -lm

desktopdir = $(datadir)/applications
Desktop_in_files = mate-night-light-properties.desktop.in
desktop_DATA = $(Desktop_in_files:.desktop.in=.desktop)

mate-night-light-properties-resources.c: org.mate.mcc.night-light.gresource.xml Makefile $(shell $(GLIB_COMPILE_RESOURCES) --generate-dependencies --sourcedir $(srcdir) $(srcdir)/org.mate.mcc.night-light.gresource.xml)
	$(AM_V_GEN) XMLLINT=$(XMLLINT) $(GLIB_COMPILE_RESOURCES) --target $@ --sourcedir $(srcdir) --generate-source --c-name night_light_properties $<

$(desktop_DATA): $(Desktop_in_files)
if USE_NLS
	$(AM_V_GEN) $(MSGFMT) --desktop --keyword= --keyword=Name --keyword=Comment --keyword=Keywords --template $< -d $(top_srcdir)/po -o $@
else
	$(AM_V_GEN) sed '/^# Translators/d' < $< > $@
endif

CLEANFILES = $(BUILT_SOURCES) $(desktop_DATA)
EXTRA_DIST = $(Desktop_in_files) org.mate.mcc.night-light.gresource.xml night-light-properties.ui

-include $(top_srcdir)/git.mk
