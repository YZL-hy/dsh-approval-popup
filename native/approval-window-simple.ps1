param(
  [Parameter(Mandatory = $true)][string]$RequestPath,
  [Parameter(Mandatory = $true)][string]$ResultPath,
  [Parameter(Mandatory = $true)][string]$ReadyPath,
  [Parameter(Mandatory = $true)][string]$ErrorPath
)
$ErrorActionPreference = 'Stop'
trap {
  try { Set-Content -LiteralPath $ErrorPath -Value ($_ | Out-String) -Encoding UTF8 } catch {}
  exit 1
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName WindowsBase
Add-Type @'
using System;
using System.Runtime.InteropServices;
public class DshPopupWin32 {
  [DllImport("dwmapi.dll")]
  public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
}
'@

$request = Get-Content -LiteralPath $RequestPath -Raw -Encoding UTF8 | ConvertFrom-Json

$contentXaml = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="#1F2329" UseLayoutRounding="True" SnapsToDevicePixels="True"
        TextElement.FontFamily="Segoe UI"
        TextOptions.TextFormattingMode="Display"
        TextOptions.TextRenderingMode="ClearType">
  <Border.Resources>
    <Style x:Key="PopupButton" TargetType="Button">
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="Background" Value="#2F6BFF"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="12,0"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="Normal"/>
      <Setter Property="FontFamily" Value="Segoe UI"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Chrome" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}"
                    CornerRadius="6" SnapsToDevicePixels="True">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Chrome" Property="Opacity" Value="0.88"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Chrome" Property="Opacity" Value="0.72"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter TargetName="Chrome" Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource PopupButton}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#F2F3F5"/>
      <Setter Property="BorderBrush" Value="#3A3F47"/>
      <Setter Property="BorderThickness" Value="1"/>
    </Style>
  </Border.Resources>
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <Border x:Name="Strip" Grid.Row="0" Background="#3A2F1C" Padding="14,7,14,7">
      <StackPanel Orientation="Horizontal">
        <Ellipse x:Name="Dot" Width="7" Height="7" Fill="#E0A63A" Margin="0,0,7,0"
                 VerticalAlignment="Center"/>
        <TextBlock x:Name="WaitingText" Text="Waiting for approval" Foreground="#E0A63A"
                   FontSize="12" FontWeight="Normal"/>
      </StackPanel>
    </Border>
    <ScrollViewer Grid.Row="1" Margin="14,9,14,0" VerticalScrollBarVisibility="Auto"
                  HorizontalScrollBarVisibility="Disabled">
      <StackPanel>
        <TextBlock x:Name="TitleText" Text="" Foreground="#F2F3F5" FontSize="14"
                   FontWeight="SemiBold" LineHeight="20" TextWrapping="Wrap"/>
        <Border x:Name="CommandBox" Background="#16191D" CornerRadius="6" Padding="8,6"
                Margin="0,7,0,0">
          <TextBlock x:Name="CommandText" Text="" Foreground="#A0A6B0" FontSize="11"
                     TextWrapping="Wrap" FontFamily="Consolas"/>
        </Border>
      </StackPanel>
    </ScrollViewer>
    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right"
                Margin="14,9,14,11">
      <Button x:Name="RejectButton" Style="{StaticResource SecondaryButton}" Content="Reject"
              MinWidth="66" Height="28" Margin="0,0,7,0"/>
      <Button x:Name="AllowButton" Style="{StaticResource PopupButton}" Content="Allow once"
              MinWidth="84" Height="28"/>
    </StackPanel>
  </Grid>
</Border>
'@

$content = [System.Windows.Markup.XamlReader]::Parse($contentXaml)
$strip = $content.FindName('Strip')
$dot = $content.FindName('Dot')
$waiting = $content.FindName('WaitingText')
$title = $content.FindName('TitleText')
$commandBox = $content.FindName('CommandBox')
$command = $content.FindName('CommandText')
$reject = $content.FindName('RejectButton')
$allow = $content.FindName('AllowButton')

$waiting.Text = [string]$request.waiting
$title.Text = [string]$request.title
$reject.Content = [string]$request.reject
$allow.Content = [string]$request.allowOnce
if ([string]::IsNullOrWhiteSpace([string]$request.command)) {
  $commandBox.Visibility = [System.Windows.Visibility]::Collapsed
} else {
  $command.Text = [string]$request.command
}

$light = $true
try {
  $personalize = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop
  $light = $personalize.AppsUseLightTheme -ne 0
} catch {}

function Brush([string]$hex) {
  return [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.ColorConverter]::ConvertFromString($hex))
}

if ($light) {
  $content.Background = Brush '#FFFFFF'
  $strip.Background = Brush '#FFF4E0'
  $dot.Fill = Brush '#C98000'
  $waiting.Foreground = Brush '#A15C00'
  $title.Foreground = Brush '#1F2329'
  $commandBox.Background = Brush '#F4F5F7'
  $command.Foreground = Brush '#5F6673'
  $reject.Foreground = Brush '#1F2329'
  $reject.BorderBrush = Brush '#D5D8DE'
} else {
  $content.Background = Brush '#1F2329'
  $strip.Background = Brush '#3A2F1C'
  $dot.Fill = Brush '#E0A63A'
  $waiting.Foreground = Brush '#E0A63A'
  $title.Foreground = Brush '#F2F3F5'
  $commandBox.Background = Brush '#16191D'
  $command.Foreground = Brush '#A0A6B0'
  $reject.Foreground = Brush '#F2F3F5'
  $reject.BorderBrush = Brush '#3A3F47'
}

$window = New-Object System.Windows.Window
$window.Title = 'DSH'
$window.Width = 392
$window.Height = 238
$window.Topmost = $true
$window.ResizeMode = [System.Windows.ResizeMode]::NoResize
$window.WindowStyle = [System.Windows.WindowStyle]::ToolWindow
$window.ShowInTaskbar = $true
$window.WindowStartupLocation = [System.Windows.WindowStartupLocation]::Manual
$window.Background = $content.Background
$window.Content = $content

$window.Add_SourceInitialized({
  try {
    $helper = New-Object System.Windows.Interop.WindowInteropHelper -ArgumentList $window
    $handle = $helper.Handle
    $dark = if ($light) { 0 } else { 1 }
    [DshPopupWin32]::DwmSetWindowAttribute($handle, 20, [ref]$dark, 4) | Out-Null
    $round = 2
    [DshPopupWin32]::DwmSetWindowAttribute($handle, 33, [ref]$round, 4) | Out-Null
  } catch {}
})

$script:done = $false
function Complete([string]$outcome) {
  if ($script:done) { return }
  $script:done = $true
  try { Set-Content -LiteralPath $ResultPath -Value $outcome -Encoding UTF8 } catch {}
  try { $window.Close() } catch {}
}

$window.Add_Loaded({
  $area = [System.Windows.SystemParameters]::WorkArea
  $width = $window.ActualWidth
  $height = $window.ActualHeight
  if ($width -le 0) { $width = $window.Width }
  if ($height -le 0) { $height = $window.Height }
  $window.Left = [Math]::Max($area.Left + 12, $area.Right - $width - 12)
  $window.Top = [Math]::Max($area.Top + 12, $area.Bottom - $height - 12)
  Set-Content -LiteralPath $ReadyPath -Value 'ready' -Encoding UTF8
})

$window.Add_Closed({
  if (-not $script:done) {
    $script:done = $true
    try { Set-Content -LiteralPath $ResultPath -Value 'cancelled' -Encoding UTF8 } catch {}
  }
})
$window.Add_PreviewKeyDown({
  param($sender, $event)
  if ($event.Key -eq [System.Windows.Input.Key]::Escape) {
    Complete 'rejected'
    $event.Handled = $true
  } elseif ($event.Key -eq [System.Windows.Input.Key]::Enter) {
    Complete 'allowed-once'
    $event.Handled = $true
  }
})

$reject.Add_Click({ Complete 'rejected' })
$allow.Add_Click({ Complete 'allowed-once' })

try {
  $sound = [string]$request.soundPath
  if (-not [string]::IsNullOrWhiteSpace($sound) -and (Test-Path -LiteralPath $sound)) {
    $player = New-Object System.Media.SoundPlayer -ArgumentList $sound
    $player.Play()
  }
} catch {}

$window.ShowDialog() | Out-Null
