import { useParams } from 'react-router-dom';
import { useAuth } from '../auth/AuthProvider';
import { RiwayatDetail } from '../features/riwayat/RiwayatDetail';
import { RiwayatList } from '../features/riwayat/RiwayatList';

export default function Riwayat() {
  const { state } = useAuth();
  const { sessionId } = useParams();
  if (state.status !== 'ready') return null;
  const workspaceId = state.workspace.id;
  return sessionId ? (
    <RiwayatDetail key={sessionId} workspaceId={workspaceId} sessionId={sessionId} />
  ) : (
    <RiwayatList workspaceId={workspaceId} />
  );
}
