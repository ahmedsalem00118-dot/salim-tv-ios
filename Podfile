platform :ios, '15.0'
install! 'cocoapods', :warn_for_unused_master_specs_repo => false
target 'SalimTV' do
  use_frameworks!
  pod 'MobileVLCKit', '~> 3.6.0'
end
post_install do |installer|
  installer.pods_project.targets.each do |t|
    t.build_configurations.each do |c|
      c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
      c.build_settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO'
    end
  end
end
