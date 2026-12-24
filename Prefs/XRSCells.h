#pragma once
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>

// 拖动滑块时发出，object 是 { 键: 数值 }，预览图跟着变
extern NSString *const XRSLiveValueNotification;

// 名称、滑块、数值在同一行，数值是默认值时标「推荐」
@interface XRSSliderCell : PSTableCell
@end

// 几个固定档位，和同一个键的滑块互相跟随。数值不在档位上时都不选中
@interface XRSPresetCell : PSTableCell
@end

// 首页的示意图：按当前大小和高度画出小窗占屏幕多少
@interface XRSPreviewCell : PSTableCell
@end
