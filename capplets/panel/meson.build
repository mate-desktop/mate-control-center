add_languages('vala', required: true, native: false)

desktop = 'mate-panel-properties.desktop'

i18n.merge_file(
  type: 'desktop',
  input: desktop + '.in',
  output: desktop,
  po_dir: po_dir,
  install: true,
  install_dir: mcc_desktopdir
)

panel_gresource = 'org.mate.mcc.panel.gresource.xml'

sources = files(
  'capplet-util.vapi',
  'mate-panel-properties.vala',
  'pp-config.vala',
  'pp-monitors.vala',
  'pp-panel.vala',
  'pp-window.vala'
)

sources += gnome.compile_resources(
  'mate-panel-properties-resources',
  panel_gresource,
  c_name: 'panel_properties'
)

executable(
  'mate-panel-properties',
  sources : sources,
  include_directories: config_inc,
  dependencies : [
    dependency('glib-2.0', version: '>= 2.64.0'),
    gio_dep,
    dependency('gio-unix-2.0'),
    gtk_dep,
    libcommon_dep,
  ],
  # valac output is not warning-clean (unused temporaries); keep the log readable.
  c_args : ['-include', 'config.h', '-w'],
  install : true,
  install_dir : get_option('bindir')
)
