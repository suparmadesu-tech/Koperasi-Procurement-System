import { useAuth } from '../auth/AuthProvider';
import { QueueScreen } from '../features/antrean/QueueScreen';

export default function Antrean() {
  const { state } = useAuth();
  if (state.status !== 'ready') return null;
  return <QueueScreen userId={state.user.id} />;
}
