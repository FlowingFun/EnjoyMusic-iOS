require 'xcodeproj'
path = 'EnjoyMusic.xcodeproj'
project = Xcodeproj::Project.open(path)
app = project.targets.find { |t| t.name == 'EnjoyMusic' }
tests = project.new_target(:ui_test_bundle, 'GestureTests', :ios, '17.0')
tests.add_dependency(app)
tests.add_file_references([project.main_group.new_file('GestureTests.swift')])
tests.build_configurations.each do |config|
  config.build_settings.merge!('GENERATE_INFOPLIST_FILE'=>'YES', 'SWIFT_VERSION'=>'5.0',
    'PRODUCT_NAME'=>'GestureTests', 'PRODUCT_MODULE_NAME'=>'GestureTests', 'TEST_TARGET_NAME'=>'EnjoyMusic', 'PRODUCT_BUNDLE_IDENTIFIER'=>'app.enjoymusic.gestures')
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.set_launch_target(app)
scheme.add_test_target(tests)
scheme.save_as(path, 'Gestures', true)
