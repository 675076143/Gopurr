//go:build !darwin && !windows

package sysproxy

func NewController() Controller { return directController{} }

func NewControllerAt(string) Controller { return NewController() }

type directController struct{}

func (directController) Enable(port int, _ *State) error { return Enable(port) }
func (directController) Restore(port int, previous *State) error {
	if supported {
		current, err := Current()
		if err != nil {
			return err
		}
		if !current.OwnedBy(port) {
			return nil
		}
	}
	if previous != nil && (previous.Enabled || previous.ProtocolsKnown) {
		return Restore(*previous)
	}
	return Disable()
}
func (directController) Close() error { return nil }

func HandleCommand([]string) (bool, error) { return false, nil }
