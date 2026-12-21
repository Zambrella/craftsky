package io.flutter.plugins.videoplayer;

import static org.mockito.Mockito.*;

import androidx.media3.common.MediaItem;
import androidx.media3.common.Player;
import androidx.media3.exoplayer.ExoPlayer;
import io.flutter.plugins.videoplayer.platformview.PlatformViewVideoPlayer;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.mockito.InOrder;
import org.robolectric.RobolectricTestRunner;

@RunWith(RobolectricTestRunner.class)
public class ReplaySeekTest {
  private ExoPlayer engine;
  private VideoPlayer player;

  @Before
  public void setUp() {
    engine = mock(ExoPlayer.class);
    player = new PlatformViewVideoPlayer(
        mock(VideoPlayerCallbacks.class), MediaItem.EMPTY, new VideoPlayerOptions(), () -> engine);
    clearInvocations(engine);
    when(engine.getPlaybackState()).thenReturn(Player.STATE_ENDED);
    when(engine.getDuration()).thenReturn(10000L);
  }

  @Test
  public void replayPreparesSamePlayerAtStart() {
    player.seekTo(0);
    InOrder order = inOrder(engine);
    order.verify(engine).stop();
    order.verify(engine).seekToDefaultPosition();
    order.verify(engine).prepare();
    verify(engine, never()).seekTo(anyLong());
    verify(engine, never()).release();
  }

  @Test
  public void scrubAfterEndPreservesTargetAndWaitsForPlay() {
    player.seekTo(5000);
    InOrder order = inOrder(engine);
    order.verify(engine).stop();
    order.verify(engine).seekTo(5000);
    order.verify(engine).prepare();
    verify(engine, never()).play();
    verify(engine, never()).release();
  }

  @Test
  public void normalSeekAndSeekToEndDoNotResetPlayback() {
    player.seekTo(10000);
    when(engine.getPlaybackState()).thenReturn(Player.STATE_READY);
    player.seekTo(0);
    verify(engine).seekTo(10000);
    verify(engine).seekTo(0);
    verify(engine, never()).stop();
    verify(engine, never()).prepare();
  }
}
