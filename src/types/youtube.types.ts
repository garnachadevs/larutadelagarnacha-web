
export interface YouTubeSearchItem {
  id?: {
    videoId?: string;
  };

  snippet?: {
    title?: string;
    description?: string;
    publishedAt?: string;

    thumbnails?: {
      high?: {
        url?: string;
      };
    };
  };
}

export interface YouTubeSearchResponse {
  items?: YouTubeSearchItem[];
}

export function isYouTubeVideoItem(
  item: YouTubeSearchItem
): item is YouTubeSearchItem & {
  id: { videoId: string };
} {
  return (
    typeof item?.id?.videoId === 'string' &&
    item.id.videoId.length > 0
  );
}
